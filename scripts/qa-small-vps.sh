#!/usr/bin/env bash
# CI only: isolated local Docker network and synthetic database, no WhatsApp service.
set -euo pipefail
: "${SAI_IMAGE:?exact prebuilt source image tag required}"
tmp=$(mktemp -d)
export COMPOSE_PROJECT_NAME="sai-qa-${GITHUB_RUN_ID:-$$}"
export SAI_PORT=39521
cp compose.production.yaml "$tmp/"
cd "$tmp"
cat > .env <<EOF
SAI_IMAGE=$SAI_IMAGE
SAI_PORT=$SAI_PORT
POSTGRES_DB=padel_sai_test
POSTGRES_USER=padel_sai_test
POSTGRES_PASSWORD=synthetic_qa_only
DATABASE_URL=postgresql://padel_sai_test:synthetic_qa_only@db:5432/padel_sai_test
OTP_HMAC_SECRET=synthetic-qa-only-otp-key-00000000000000000
QR_HMAC_SECRET=synthetic-qa-only-qr-key-000000000000000000
OTP_PROVIDER=disabled
NODE_ENV=production
HOST=0.0.0.0
PORT=3000
FCM_ENABLED=0
EOF
dc(){ docker compose -f compose.production.yaml "$@"; }
cleanup(){ dc down -v --remove-orphans >/dev/null 2>&1 || true; rm -rf "$tmp"; }
trap cleanup EXIT
dc config --quiet
dc up -d
for attempt in $(seq 1 30); do
 if curl -fsS --max-time 3 "http://127.0.0.1:$SAI_PORT/api/v1/health" >/dev/null 2>&1; then break; fi
 sleep 2
done
api=$(dc ps -q api); db=$(dc ps -q db)
for i in "$api" "$db"; do docker inspect --format '{{.Name}} memory={{.HostConfig.Memory}} swap_total={{.HostConfig.MemorySwap}} nano_cpus={{.HostConfig.NanoCpus}} pids={{.HostConfig.PidsLimit}}' "$i"; done
test "$(docker inspect --format '{{.HostConfig.Memory}}' "$api")" = 1310720000
test "$(docker inspect --format '{{.HostConfig.Memory}}' "$db")" = 402653184
test "$(docker inspect --format '{{.HostConfig.NanoCpus}}' "$api")" = 700000000
test "$(docker inspect --format '{{.HostConfig.NanoCpus}}' "$db")" = 300000000
# Verify actual packaged admin/account/health endpoints and no external WhatsApp/FCM.
curl -fsS --max-time 5 "http://127.0.0.1:$SAI_PORT/api/v1/health" | grep -q '"ok":true'
curl -fsS --max-time 5 "http://127.0.0.1:$SAI_PORT/admin/" | grep -q 'Кабинет клуба'
curl -fsS --max-time 5 "http://127.0.0.1:$SAI_PORT/account/" | grep -q 'Удаление аккаунта'
docker stats --no-stream --format '{{.Name}} idle_memory={{.MemUsage}} CPU={{.CPUPerc}}' "$api" "$db"
# Seed explicitly synthetic customers and sessions only inside this ephemeral DB.
docker exec -i "$db" psql -v ON_ERROR_STOP=1 -U padel_sai_test -d padel_sai_test <<'SQL'
UPDATE club_settings SET configured=true,cancellation_minutes=0;
INSERT INTO courts(name,type,price_kzt,slot_minutes,open_minute,close_minute) VALUES('Synthetic court','Double',10000,60,0,1440);
WITH clients_new AS (
 INSERT INTO clients(phone,name,consents_at)
 SELECT '+7700900000'||i, 'Synthetic QA '||i, now() FROM generate_series(1,6) i
 RETURNING id,phone
)
INSERT INTO sessions(token_hash,client_id,expires_at)
SELECT encode(sha256(convert_to(repeat('a',42)||right(phone,1),'UTF8')),'hex'),id,now()+interval '1 hour' FROM clients_new;
SQL
# Start exactly one Chromium synthetic profile in the API cgroup. Load no public
# URLs and no real account. Simultaneously exercise API health+DB connection.
docker exec -i "$api" node - <<'JS' &
const puppeteer=require('puppeteer');
const fs=require('node:fs/promises');
(async()=>{
 const home=await fs.mkdtemp('/run/whatsapp/synthetic-');
 const browser=await puppeteer.launch({executablePath:'/usr/bin/chromium',headless:true,userDataDir:home,args:['--no-sandbox','--disable-dev-shm-usage','--disable-background-networking','--disable-component-update','--disable-sync','--no-first-run','--disable-default-apps','--disable-features=Translate,OptimizationHints']});
 try{
 const p=await browser.newPage();
 await p.setRequestInterception(true);p.on('request',r=>r.url().startsWith('data:')||r.url()==='about:blank'?r.continue():r.abort());
 await p.goto('data:text/html,<title>Isolated Chromium resource fixture</title><h1>Synthetic app only</h1>');
 await p.evaluate(()=>{window.syntheticDOM=[];for(let i=0;i<2500;i++){const el=document.createElement('div');el.textContent='Synthetic message row '+i;document.body.append(el);window.syntheticDOM.push(el);}window.syntheticMemory=new Uint8Array(80*1024*1024);for(let i=0;i<window.syntheticMemory.length;i+=4096)window.syntheticMemory[i]=1;});
 console.log('Synthetic Chromium ready; no WhatsApp login or network requests');
 await new Promise(r=>setTimeout(r,25000));
 }finally{await browser.close();await fs.rm(home,{recursive:true,force:true});}
})().catch(e=>{console.error('Synthetic Chromium fixture failed',e.name);process.exitCode=1});
JS
browser_pid=$!
sleep 8
# 60 requests with 6 concurrent clients, latency excludes browser startup.
python3 - <<'PY'
import os,time,urllib.request,concurrent.futures,json,datetime
base='http://127.0.0.1:'+os.environ['SAI_PORT']+'/api/v1/'
day=(datetime.datetime.now(datetime.timezone.utc).date()+datetime.timedelta(days=2)).isoformat()
def req(route, client, body=None):
 t=time.monotonic()
 data=None if body is None else json.dumps(body).encode()
 request=urllib.request.Request(base+route,data=data,headers={'Authorization':'Bearer '+'a'*42+str(client),'Content-Type':'application/json'})
 with urllib.request.urlopen(request,timeout=10) as r:
  assert r.status in [200,201]
  return json.load(r),(time.monotonic()-t)*1000
slots,_=req('slots?date='+day,1); assert len(slots)>=6
def book(i):
 s=slots[i-1]
 item,_=req('bookings',i,{'courtId':s['court_id'],'startsAt':s['starts_at'],'priceKzt':s['price_kzt'],'requestKey':'synthetic-'+str(i)})
 assert item['id'];return item['id']
with concurrent.futures.ThreadPoolExecutor(6) as pool: bookings=list(pool.map(book,range(1,7)))
assert len(set(bookings))==6
def probe(i):
 client=i%6+1
 path=['me','bookings','slots?date='+day,'health'][i%4]
 _,ms=req(path,client);return ms
with concurrent.futures.ThreadPoolExecutor(6) as pool: lat=list(pool.map(probe,range(60)))
p95=sorted(lat)[int(len(lat)*0.95)-1]
print(f'API six concurrent bookings + 60/60 reads (me/bookings/availability/health), p95={p95:.1f}ms, max={max(lat):.1f}ms')
assert p95<2000
with concurrent.futures.ThreadPoolExecutor(6) as pool:
 list(pool.map(lambda i:req('bookings/'+bookings[i-1]+'/cancel',i,{}),range(1,7)))
print('Six concurrent booking cancellations passed')
PY
docker stats --no-stream --format '{{.Name}} browser_loaded_memory={{.MemUsage}} CPU={{.CPUPerc}}' "$api" "$db"
# cgroup v2 actual memory.current, memory.peak, OOM counters when available.
for i in "$api" "$db"; do docker exec "$i" sh -c 'for f in memory.current memory.peak memory.events; do if [ -r /sys/fs/cgroup/$f ]; then printf "%s: " "$f"; cat /sys/fs/cgroup/$f; fi; done; if [ -r /sys/fs/cgroup/memory.events ] && grep -Eq "^(oom|oom_kill) [1-9][0-9]*$" /sys/fs/cgroup/memory.events; then exit 1; fi'; done
wait "$browser_pid"
test "$(docker inspect --format '{{.State.OOMKilled}} {{.RestartCount}}' "$api")" = 'false 0'
test "$(docker inspect --format '{{.State.OOMKilled}} {{.RestartCount}}' "$db")" = 'false 0'
docker stats --no-stream --format '{{.Name}} final_memory={{.MemUsage}} CPU={{.CPUPerc}}' "$api" "$db"
curl -fsS --max-time 5 "http://127.0.0.1:$SAI_PORT/api/v1/health" | grep -q '"ok":true'
echo "Resource-limited trial passed; synthetic Chromium is not a live WhatsApp workload."
