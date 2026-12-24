import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

test("only selected stills cross the bridge, camera stop preserves voice and labels buffered frames", async () => {
  const source = readFileSync(new URL("../../OpenFoodJournal/Views/Chat/AssistantLiveCamera.swift", import.meta.url), "utf8");
  const script = source.split("<script>")[1].split("</script>")[0];
  const messages = [], sent = [], tracks = [];
  let current = "front";
  const mic = {enabled:true,stop(){this.stopped=true}};
  const video = {stop(){this.stopped=true}};
  const preview = {videoWidth:480,videoHeight:640,readyState:4};
  const channel = {readyState:"open",send:value=>sent.push(JSON.parse(value))};
  class Peer {
    createDataChannel(label) { assert.equal(label,"oai-events"); return channel; }
    addTrack(track) { assert.equal(track,mic); }
    addTransceiver(kind,options) {
      assert.equal(kind,"video");
      assert.equal(options.direction,"sendonly");
      return {sender:{replaceTrack:async track=>tracks.push(track)}};
    }
    async createOffer(){return {sdp:"test"}}
    async setLocalDescription(){}
  }
  const run = vm.runInNewContext(script+"\ncontrol", {
    RTCPeerConnection:Peer,crypto,
    webkit:{messageHandlers:{live:{postMessage:event=>messages.push(event)}}},
    navigator:{mediaDevices:{getUserMedia:async()=>({getAudioTracks:()=>[mic],getVideoTracks:()=>[video]})}},
    document:{querySelector:()=>preview,createElement:()=>({
      getContext:()=>({drawImage(){}}),toDataURL:()=>"data:image/jpeg;base64,"+current
    })}
  });
  await run("start");
  await run("video");
  assert.equal(messages.filter(e=>e.type==="frame").length,0);
  await run("frame");
  current = "ingredients";
  await run("frame");
  await run("video");
  await run("frame");
  assert.deepEqual(messages.filter(e=>e.type==="frame").map(e=>e.data),["front","ingredients"]);
  assert.equal(tracks.at(-1),null);
  assert.equal(video.stopped,true);
  assert.equal(mic.enabled,true);
  assert.equal(mic.stopped,undefined);
  assert.equal(sent.at(-1).type,"session.thinking.append");
  assert.match(sent.at(-1).content,/buffered frames are historical/);
  await run("stop");
  assert.equal(mic.stopped,true);
  assert.equal(sent.at(-1).type,"session.close");
});
