import test from "node:test";
import assert from "node:assert/strict";
import { makeRelay } from "./relay.mjs";
import { once } from "node:events";

test("authenticated SDP only, exact model, client delegation, no fallback", async t => {
  const pairing = "ofj_live_" + "x".repeat(43);
  let requests = [];
  const relay = makeRelay("test-key", pairing, async (url, options) => {
    requests.push([url, JSON.parse(options.body)]);
    return requests.length === 1
      ? Response.json({session:{id:"live"},transport:{sdp:"v=0\r\nanswer"}},{status:201})
      : new Response("private failure", {status:403});
  });
  relay.listen(0, "127.0.0.1");
  await once(relay, "listening");
  t.after(() => relay.close());
  const url = "http://127.0.0.1:" + relay.address().port + "/session";
  const body = "v=0\r\nm=audio 9\r\nm=video 9\r\na=rtpmap:99 H264/90000";
  const headers = {"content-type":"application/sdp", authorization: "Bearer " + pairing};
  assert.equal((await fetch(url,{method:"POST",body})).status,401);
  assert.equal((await fetch(url,{method:"POST",headers:{...headers,Origin:"https://example.org"},body})).status,401);
  assert.equal((await fetch(url,{method:"POST",headers:{...headers,"content-type":"text/plain"},body})).status,415);
  assert.equal((await fetch(url,{method:"POST",headers,body:"bad"})).status,400);
  assert.equal((await fetch(url,{method:"POST",headers,body})).status,201);
  assert.equal(requests[0][0],"https://api.openai.com/v1/live/sessions");
  assert.equal(requests[0][1].session.model,"gpt-live-1.2");
  assert.equal(requests[0][1].session.store,false);
  assert.deepEqual(requests[0][1].session.delegation,{type:"client"});
  const denied = await fetch(url,{method:"POST",headers,body});
  assert.equal(denied.status,403);
  assert.equal(await denied.text(),"");
  assert.equal(requests.length,2);
});

test("reject project credentials, malformed replies, redirects and repeated starts", async t => {
  assert.throws(() => makeRelay("key","sk-" + "a".repeat(64)));
  const pairing = "ofj_live_" + "z".repeat(43);
  let attempts = 0;
  const relay = makeRelay("key",pairing,async (_, opts) => {
    assert.equal(opts.redirect,"error");
    attempts++;
    if (attempts === 1) return new Response(null,{status:307});
    if (attempts === 2) return Response.json({session:{id:"abc"},transport:{sdp:"wrong"}},{status:201});
    return new Response("upstream details",{status:attempts === 3 ? 401 : 429});
  });
  relay.listen(0,"127.0.0.1");
  await once(relay,"listening");
  t.after(()=>relay.close());
  for (const status of [502,502,403,429,429]) {
    const result = await fetch("http://127.0.0.1:"+relay.address().port+"/session",{
      method:"POST",headers:{"Content-Type":"application/sdp",authorization:"Bearer "+pairing},
      body:"v=0\r\nm=audio 9\r\nm=video 9\r\na=rtpmap:99 H264/90000"
    });
    assert.equal(result.status,status);
    assert.equal(await result.text(),"");
  }
  assert.equal(attempts,4);
});
