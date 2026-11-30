const {test}=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const {parseRecipients,resolveRecipients,addOne}=require('../server');
const teamId='11111111-1111-1111-1111-111111111111';
const groupId='22222222-2222-2222-2222-222222222222';
const channelId='19:abc@thread.tacv2';
function client(handler){
  const calls=[];
  return {calls,request:async command=>{calls.push(command);return handler(command);}};
}
function notFound(){const e=Error('Resource does not exist');e.status=404;return e;}
test('recipients can be separated by new lines, commas, and semicolons without duplicates',()=>{
  assert.deepEqual(parseRecipients('a@x.dk, b@x.dk;\nA@X.dk\r\n\n Group One '),['a@x.dk','b@x.dk','Group One']);
  assert.deepEqual(parseRecipients(['a@x.dk',' ','a@x.dk',5]),['a@x.dk']);
  assert.deepEqual(parseRecipients(undefined),[]);
});
test('users and groups are resolved to one de-duplicated list of users',async()=>{
  const token=client(({url})=>{
    if(url.includes('/users/a%40x.dk'))return {id:'u1',displayName:'Anna',userPrincipalName:'a@x.dk'};
    if(url.includes('/groups?'))return {value:[{id:groupId,displayName:'Sales'}]};
    if(url.includes('/transitiveMembers/'))return {value:[{id:'u1',displayName:'Anna'},{id:'u2',displayName:'Ben'}]};
    throw Error('unexpected '+url);
  });
  const found=await resolveRecipients(token,['a@x.dk','Sales']);
  assert.deepEqual(found.users.map(u=>u.id),['u1','u2']);
  assert.equal(found.users[1].source,'Sales');
  assert.match(found.results[0].status,/Group "Sales": 2 users found/);
  assert.match(token.calls.find(c=>c.url.includes('/groups?')).url,/displayName%20eq%20'Sales'|displayName%20eq%20%27Sales%27/);
});
test('an email address that is not a user falls back to a group and a GUID to a group id',async()=>{
  const token=client(({url})=>{
    if(url.includes('/users/'))throw notFound();
    if(url.includes('/groups?'))return {value:[{id:groupId,displayName:'Team mail'}]};
    if(url.includes('/groups/'+groupId+'?'))return {id:groupId,displayName:'By id'};
    if(url.includes('/transitiveMembers/'))return {value:[{id:'u9',displayName:'Zed'}]};
    throw Error('unexpected '+url);
  });
  const found=await resolveRecipients(token,['team@x.dk',groupId]);
  assert.deepEqual(found.users.map(u=>u.id),['u9']);
  assert.equal(found.results.length,2);
});
test('unknown and ambiguous entries are reported while the rest continues',async()=>{
  const token=client(({url})=>{
    if(url.includes('/users/ok%40x.dk'))return {id:'u1',displayName:'Ok'};
    if(url.includes('/users/'))throw notFound();
    if(url.includes('Twice'))return {value:[{id:'g1',displayName:'Twice'},{id:'g2',displayName:'Twice'}]};
    return {value:[]};
  });
  const found=await resolveRecipients(token,['missing@x.dk','Twice','ok@x.dk']);
  assert.deepEqual(found.users.map(u=>u.id),['u1']);
  assert.match(found.results[0].status,/^Error: No user or group was found/);
  assert.match(found.results[1].status,/^Error: Several groups/);
});
test('a refused group read points to the GroupMember.Read.All consent',async()=>{
  const token=client(()=>{const e=Error('Forbidden');e.status=403;throw e;});
  const found=await resolveRecipients(token,['Sales']);
  assert.match(found.results[0].status,/GroupMember\.Read\.All/);
});
test('too many users are rejected',async()=>{
  const token=client(({url})=>({id:url,displayName:'x'}));
  await assert.rejects(resolveRecipients(token,['a@x.dk','b@x.dk','c@x.dk'],2),/more than 2 users/);
});
test('a channel type is checked once per run when a verified set is shared',async()=>{
  const token=client(command=>{
    if(command.url.includes('membershipType'))return {membershipType:'standard'};
    return {value:[]};
  });
  const verified=new Set(),options={syncDelayMs:0,retryDelayMs:0,verified};
  await addOne(token,{name:'General',teamId,type:'standard',channelId},'u1',new Map(),options);
  await addOne(token,{name:'General',teamId,type:'standard',channelId},'u2',new Map(),options);
  assert.equal(token.calls.filter(c=>c.url.includes('membershipType')).length,1);
});
test('the page offers team search and several users or groups',()=>{
  const html=fs.readFileSync(path.join(__dirname,'..','public','index.html'),'utf8');
  assert.match(html,/<input id="teamSearch" type="search"/);
  assert.match(html,/<textarea id="user"/);
});
