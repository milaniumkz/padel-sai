'use strict';
const $=id=>document.getElementById(id);let challenge='',message='',supportStatus='checking',lang='ru';
const words={
 title:['Удаление аккаунта','Аккаунтты жою'],
 intro:['Подтвердите владение номером одноразовым кодом WhatsApp. После запроса вы выйдете из аккаунта. Сотрудник клуба проверит незавершённые записи, действующие абонементы и бонусы; личные сведения будут обезличены, учётные записи сохранятся только в объёме необходимых обязательств.','Телефон нөміріне иелік ететініңізді бір реттік WhatsApp кодымен растаңыз. Сұраныстан кейін аккаунттан шығасыз. Клуб қызметкері аяқталмаған броньдарды, жарамды абонементтерді және бонустарды тексереді; дербес деректер жойылады, жазбалар қажетті міндеттемелер көлемінде ғана сақталады.'],
 phone:['Телефон','Телефон'],code:['Код WhatsApp','WhatsApp коды'],noWhatsapp:['Нет доступа к WhatsApp?','WhatsApp қолжетімсіз бе?'],
 alternative:['Если код получить невозможно, воспользуйтесь отдельным каналом поддержки клуба. Сотрудник должен подтвердить владение аккаунтом до обработки запроса. Удаление без подтверждения не выполняется.','Код алу мүмкін болмаса, клубтың бөлек қолдау арнасына хабарласыңыз. Сұранысты өңдеу алдында қызметкер аккаунтқа иелік ететініңізді растауы керек. Растаусыз жою жүргізілмейді.'],
 support:['Обратиться в поддержку','Қолдауға хабарласу'],checking:['Проверяем доступность канала поддержки…','Қолдау арнасы тексерілуде…'],
 available:['Запрос можно направить без получения кода WhatsApp.','Сұранысты WhatsApp кодынсыз жіберуге болады.'],
 unavailable:['Канал поддержки пока не настроен. Перед публичным запуском клуб должен предоставить действующий контакт.','Қолдау арнасы әлі бапталмаған. Жария іске қосу алдында клуб жарамды байланыс дерегін көрсетуі керек.'],
 receive:['Получить код','Код алу'],submit:['Отправить запрос','Сұранысты жіберу'],sent:['Код выслан в WhatsApp.','Код WhatsApp-қа жіберілді.'],
 confirmed:['Запрос принят. Сотрудник клуба обработает его.','Сұраныс қабылданды. Клуб қызметкері оны өңдейді.'],
 error:['Не удалось выполнить запрос. Проверьте код или повторите позже.','Сұранысты орындау мүмкін болмады. Кодты тексеріңіз немесе кейінірек қайталаңыз.'],
 confirm:['Подтверждаете запрос на удаление аккаунта?','Аккаунтты жою сұранысын растайсыз ба?']
};
const t=k=>words[k]?.[lang==='kk'?1:0]||'';
function render(){document.documentElement.lang=lang;$('language').textContent=lang==='kk'?'РУС':'ҚАЗ';document.title='PADEL SAI — '+t('title');for(const e of document.querySelectorAll('[data-i18n]'))e.textContent=t(e.dataset.i18n);$('send').textContent=t(challenge?'submit':'receive');$('msg').textContent=t(message);$('supportStatus').textContent=t(supportStatus);}
$('language').onclick=()=>{lang=lang==='ru'?'kk':'ru';render();};
async function post(path,body,token){const r=await fetch('/api/v1/'+path,{method:'POST',headers:{'Content-Type':'application/json',...(token?{Authorization:'Bearer '+token}:{})},body:JSON.stringify(body)});if(!r.ok)throw Error('REQUEST_FAILED');return r.json();}
$('f').onsubmit=async e=>{e.preventDefault();const b=$('send');b.disabled=true;try{if(!challenge){const x=await post('auth/request',{phone:$('phone').value});challenge=x.challengeId;$('phone').readOnly=true;$('codeLabel').hidden=false;message='sent';}else{if(!confirm(t('confirm')))return;const x=await post('auth/verify',{phone:$('phone').value,code:$('code').value,challengeId:challenge,accept:true});await post('me/delete',{},x.token);$('f').hidden=true;message='confirmed';}}catch{message='error';}finally{b.disabled=false;render();}};
(async()=>{try{const r=await fetch('/api/v1/account/support');if(!r.ok)throw Error();const {url}=await r.json();if(!url)throw Error();const link=$('supportLink');link.href=url;link.hidden=false;supportStatus='available';}catch{supportStatus='unavailable';}finally{render();}})();
render();
