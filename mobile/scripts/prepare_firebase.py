#!/usr/bin/env python3
"""Generate local build-only FCM options from downloaded client SDK configuration.
No server secret, token or private key is accepted or embedded.
"""
import argparse,json,plistlib,pathlib,shutil
p=argparse.ArgumentParser()
p.add_argument('config_dir',type=pathlib.Path)
p.add_argument('--output',required=True,type=pathlib.Path)
a=p.parse_args()
root=pathlib.Path(__file__).resolve().parent.parent
d=a.config_dir
android=json.loads((d/'google-services.json').read_text())
ios=plistlib.loads((d/'GoogleService-Info.plist').read_bytes())
web=json.loads((d/'firebase-js-config.json').read_text())
vapid=(d/'vapid-public-key').read_text().strip()
project='padel-sai-milanium'
sender='936158766439'
client=next(c for c in android['client'] if c['client_info']['android_client_info']['package_name']=='kz.padelsai.padel_sai')
assert android['project_info']['project_id']==ios['PROJECT_ID']==web['projectId']==project
assert android['project_info']['project_number']==ios['GCM_SENDER_ID']==web['messagingSenderId']==sender
assert ios['BUNDLE_ID']=='kz.padelsai.padelSai'
assert len(vapid)==87
keys={'FCM_ENABLED':'true','FIREBASE_PROJECT_ID':project,'FIREBASE_MESSAGING_SENDER_ID':sender,
'FIREBASE_ANDROID_APP_ID':client['client_info']['mobilesdk_app_id'],'FIREBASE_ANDROID_API_KEY':client['api_key'][0]['current_key'],
'FIREBASE_IOS_APP_ID':ios['GOOGLE_APP_ID'],'FIREBASE_IOS_API_KEY':ios['API_KEY'],
'FIREBASE_WEB_APP_ID':web['appId'],'FIREBASE_WEB_API_KEY':web['apiKey'],'FIREBASE_VAPID_PUBLIC_KEY':vapid}
for src,dst in [('google-services.json',root/'android'/'app'/'google-services.json'),('GoogleService-Info.plist',root/'ios'/'Runner'/'GoogleService-Info.plist')]:
 shutil.copyfile(d/src,dst)
 dst.chmod(0o600)
a.output.write_text(json.dumps(keys,indent=2)+'\n')
a.output.chmod(0o600)
worker='''// Generated client configuration: no signing or service credentials.
importScripts('https://www.gstatic.com/firebasejs/13.4.0/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/13.4.0/firebase-messaging-compat.js');
firebase.initializeApp(CONFIG);
firebase.messaging();
// Firebase displays background notification payloads automatically. Do not display a duplicate.
'''
cfg={k:web[k] for k in ['apiKey','projectId','messagingSenderId','appId']}
(root/'web'/'firebase-messaging-sw.js').write_text(worker.replace('CONFIG',json.dumps(cfg)))
print('Verified registered Android, iOS, web IDs; generated build options and web push service worker.')
