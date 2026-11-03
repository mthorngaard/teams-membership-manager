const {test}=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const {GraphClient}=require('../graph-client');
test('extracts the Microsoft sign-in code and uses a fixed Microsoft link',()=>{
  const client=new GraphClient();
  client.captureLoginMessage('To sign in, use a web browser to open the page https://microsoft.com/devicelogin and enter the code ABC123XYZ to authenticate.');
  assert.deepEqual(client.deviceLogin,{code:'ABC123XYZ',verificationUrl:'https://microsoft.com/devicelogin'});
});
test('sign-in takes its own device-code token instead of DeviceCodeCredential',()=>{
  const worker=fs.readFileSync(path.join(__dirname,'..','graph-worker.ps1'),'utf8');
  assert.equal(worker.includes('-UseDeviceCode'),false);
  assert.match(worker,/oauth2\/v2\.0\/devicecode/);
  assert.match(worker,/Connect-MgGraph -AccessToken/);
});
