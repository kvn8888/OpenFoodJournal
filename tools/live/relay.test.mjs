import test from "node:test";
import assert from "node:assert/strict";
import { makeRelay } from "./relay.mjs";
import { once } from "node:events";

test("authenticated SDP only, exact model, client delegation, no fallback", async t => {
  const pairing = "x".repeat(32);
  let requests = [];
  const relay = makeRelay("test-key", pairing, async (url, options) => {
    requests.push([url, JSON.parse(options.body)]);
    return requests.length === 1
      ? Response.json({session:{id:"live"},transport:{sdp:"answer"}},{status:201})
      : new Response("private failure", {status:403});
  });
  relay.listen(0, "127.0.0.1");
  await once(relay, "listening");
  t.after(() => relay.close());
  const url = "http://127.0.0.1:" + relay.address().port + "/session";
  const body = "v=0\r\nm=audio 9\r\nm=video 9\r\na=rtpmap:99 H264/90000";
  const headers = {authorization: "Bearer " + pairing};
  assert.equal((await fetch(url,{method:"POST",body})).status,403);
  assert.equal((await fetch(url,{method:"POST",headers,body:"bad"})).status,400);
  assert.equal((await fetch(url,{method:"POST",headers,body})).status,201);
  assert.equal(requests[0][0],"https://api.openai.com/v1/live/sessions");
  assert.equal(requests[0][1].session.model,"gpt-live-1.2");
  assert.deepEqual(requests[0][1].session.delegation,{type:"client"});
  const denied = await fetch(url,{method:"POST",headers,body});
  assert.equal(denied.status,403);
  assert.equal(await denied.text(),"");
  assert.equal(requests.length,2);
});
