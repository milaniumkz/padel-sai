const fs=require('fs');fs.mkdirSync('public/vendor',{recursive:true});fs.copyFileSync(require.resolve('jsqr/dist/jsQR.js'),'public/vendor/jsQR.js');
