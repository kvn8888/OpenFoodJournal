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
    RTCPeerConnection:Peer,crypto,setTimeout,clearTimeout,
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

function call({denyCamera = false, state = "open"} = {}) {
  const source = readFileSync(new URL("../../OpenFoodJournal/Views/Chat/AssistantLiveCamera.swift", import.meta.url), "utf8");
  const script = source.split("<script>")[1].split("</script>")[0];
  const messages = [], sent = [], timers = new Map();
  let peer, timer = 0;
  const mic = {enabled:true,stop(){this.stopped=true}};
  class Peer {
    constructor(){peer=this;this.connectionState="connected"}
    createDataChannel(){return {readyState:state,send:value=>sent.push(JSON.parse(value))}}
    addTrack(){}
    addTransceiver(){return {sender:{replaceTrack:async()=>{}}}}
    async createOffer(){return {sdp:"test"}}
    async setLocalDescription(){}
    close(){this.closed=true}
  }
  const run = vm.runInNewContext(script+"\ncontrol", {
    RTCPeerConnection:Peer,crypto,
    setTimeout:work=>{timers.set(++timer,work);return timer},clearTimeout:id=>timers.delete(id),
    webkit:{messageHandlers:{live:{postMessage:event=>messages.push(event)}}},
    navigator:{mediaDevices:{getUserMedia:async request=>{
      if (request.video && denyCamera) throw new Error("NotAllowedError");
      return {getAudioTracks:()=>[mic],getVideoTracks:()=>[{stop(){}}]};
    }}},
    document:{querySelector:()=>({}),createElement:()=>({})}
  });
  return {run,messages,sent,mic,timers,change(value){peer.connectionState=value;peer.onconnectionstatechange()},get peer(){return peer}};
}

test("refusing the camera keeps the voice call and allows another try", async () => {
  const live = call({denyCamera:true});
  await live.run("start");
  await live.run("video");
  await live.run("video");
  assert.equal(live.messages.filter(event=>event.type==="camera.unavailable").length,2);
  assert.equal(live.messages.some(event=>event.type==="error"),false);
  assert.equal(live.mic.stopped,undefined);
});

test("a short network drop recovers, a long one ends the call", async () => {
  const live = call();
  await live.run("start");
  live.change("disconnected");
  assert.equal(live.messages.at(-1).steady,false);
  live.change("connected");
  assert.equal(live.messages.at(-1).steady,true);
  assert.equal(live.timers.size,0);
  assert.equal(live.messages.some(event=>event.type==="error"),false);
  live.change("disconnected");
  [...live.timers.values()][0]();
  assert.equal(live.messages.at(-1).type,"error");
});

test("cancelling before the call connects closes at once", async () => {
  const live = call({state:"connecting"});
  await live.run("start");
  await live.run("stop");
  assert.equal(live.peer.closed,true);
  assert.equal(live.mic.stopped,true);
  assert.equal(live.messages.at(-1).type,"session.closed");
  assert.equal(live.sent.length,0);
});
