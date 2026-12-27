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

function call({denyCamera = false, state = "open", replaceTrack = async () => {}} = {}) {
  const source = readFileSync(new URL("../../OpenFoodJournal/Views/Chat/AssistantLiveCamera.swift", import.meta.url), "utf8");
  const script = source.split("<script>")[1].split("</script>")[0];
  const messages = [], sent = [], timers = new Map();
  const tracks = [], preview = {srcObject:null,readyState:4,videoWidth:480,videoHeight:640};
  let peer, timer = 0;
  const mic = {enabled:true,stop(){this.stopped=true}};
  class Peer {
    constructor(){peer=this;this.connectionState="connected"}
    createDataChannel(){return {readyState:state,send:value=>sent.push(JSON.parse(value))}}
    addTrack(){}
    addTransceiver(){return {sender:{replaceTrack}}}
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
      if (request.audio) return {getAudioTracks:()=>[mic]};
      const track = {readyState:"live",stop(){this.readyState="ended"}};
      tracks.push(track);
      return {getVideoTracks:()=>[track]};
    }}},
    document:{querySelector:()=>preview,createElement:()=>({
      getContext:()=>({drawImage(){}}),toDataURL:()=>"data:image/jpeg;base64,still"
    })}
  });
  return {run,messages,sent,mic,timers,tracks,preview,change(value){peer.connectionState=value;peer.onconnectionstatechange()},get peer(){return peer}};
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

test("rejected camera attachment stops capture, preserves voice and permits a fresh retry", async () => {
  const attempts = [];
  const live = call({replaceTrack:async track=>{
    attempts.push(track);
    if (attempts.length === 1) throw new Error("attach failed");
  }});
  await live.run("start");
  await live.run("video");
  await live.run("frame");
  assert.equal(live.tracks[0].readyState,"ended");
  assert.equal(live.preview.srcObject,null);
  assert.deepEqual(live.messages.map(e=>e.type),["offer","camera.unavailable"]);
  assert.deepEqual(live.sent,[]);
  assert.equal(live.mic.stopped,undefined);
  assert.equal(live.mic.enabled,true);
  await live.run("mic");
  assert.equal(live.messages.at(-1).muted,true);
  await live.run("video");
  assert.equal(attempts.length,2);
  assert.notEqual(attempts[0],attempts[1]);
  assert.equal(live.preview.srcObject.getVideoTracks()[0],attempts[1]);
  assert.equal(live.mic.enabled,false);
  assert.deepEqual(live.messages.filter(e=>e.type==="video").map(e=>[e.on,e.epoch]),[[true,1]]);
  await live.run("frame");
  assert.equal(live.messages.at(-1).data,"still");
  assert.equal(live.messages.at(-1).epoch,1);
});

test("a rejected detach still reports the stopped camera and permits sharing again", async () => {
  const live = call({replaceTrack:async track=>{if (!track) throw new Error("detach failed")}});
  await live.run("start");
  await live.run("video");
  const first = live.tracks[0];
  await live.run("video");
  assert.equal(first.readyState,"ended");
  assert.equal(live.preview.srcObject,null);
  assert.match(live.sent.at(-1).content,/buffered frames are historical/);
  await live.run("video");
  first.onended();
  assert.equal(live.mic.stopped,undefined);
  assert.deepEqual(live.messages.filter(e=>e.type==="video").map(e=>[e.on,e.epoch]),
    [[true,1],[false,2],[true,3]]);
});

for (const outcome of ["resolve","reject"]) {
  test("ending during attachment prevents late camera events on "+outcome, async () => {
    let finish, started;
    const attaching = new Promise(resolve=>{started=resolve});
    const live = call({replaceTrack:()=>new Promise((resolve,reject)=>{
      finish = outcome === "resolve" ? resolve : ()=>reject(new Error("closed"));
      started();
    })});
    await live.run("start");
    const sharing = live.run("video");
    await attaching;
    await live.run("video");
    await live.run("frame");
    assert.equal(live.tracks.length,1);
    await live.run("stop");
    assert.equal(live.tracks[0].readyState,"ended");
    assert.equal(live.preview.srcObject,null);
    finish();
    await sharing;
    assert.deepEqual(live.messages.map(e=>e.type),["offer"]);
    assert.deepEqual(live.sent.map(e=>e.type),["session.close"]);
  });
}

test("a camera that ends during attachment never reports sharing", async () => {
  const live = call({replaceTrack:async track=>{track.readyState="ended"}});
  await live.run("start");
  await live.run("video");
  assert.deepEqual(live.messages.map(e=>e.type),["offer","camera.unavailable"]);
  assert.equal(live.preview.srcObject,null);
  assert.equal(live.mic.stopped,undefined);
  assert.deepEqual(live.sent,[]);
});
