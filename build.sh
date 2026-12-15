#!/usr/bin/env bash
set -euo pipefail
archive=$(mktemp -t vesper-reach-XXXXXX.zip)
trap 'rm -f "$archive"' EXIT
cat package/part-00 package/part-01 package/part-02 package/part-03 > "$archive"
printf '%s  %s\n' '891ea8f37c30304dfbffec0b817d3986021566e1386492abccc84e820dba2d8d' "$archive" | sha256sum -c -
if command -v unzip >/dev/null; then unzip -q -o "$archive"; else python3 -m zipfile -e "$archive" .; fi
test -s dist/index.html && test -s dist/vr.js && test -s dist/assets/tree.glb

# Quest file selection and VR navigation fix.
git apply --check <<'VESPER_AUDIO_PATCH'
diff --git a/dist/main.js b/dist/main.js
index ad81750..968daec 100644
--- a/dist/main.js
+++ b/dist/main.js
@@ -38,7 +38,7 @@ function compass(){
 }
 function toast(s){$('toast').textContent=s;$('toast').style.opacity=1;clearTimeout(toastTimer);toastTimer=setTimeout(()=>$('toast').style.opacity=0,2100)}
 function reset(){keys={};stick=[0,0];look=stickId=null;$('stick').firstElementChild.style.transform=''}
-function show(title,content){reset();panel.classList.remove('timePanel');$('heading').textContent=title;$('content').innerHTML=content;if(!panel.open)panel.showModal()}
+function show(title,content){reset();panel.classList.remove('timePanel');$('heading').textContent=title;$('content').innerHTML=content;if(!panel.open){try{panel.showModal()}catch{panel.setAttribute('open','')}}}
 function goto(i){
  let [name,x,z,h,a]=destinations[i]
  floor=h;yaw=a;pitch=-.066;rig.position.set(x,h,z);rig.rotation.y=a;cam.rotation.x=pitch;reset();panel.close()
@@ -78,7 +78,7 @@ function settings(){
  $('clockLink').onclick=clockPanel;$('audioLink').onclick=()=>audioPanel(show)
  $('home').onclick=()=>goto(0);$('flash').onclick=()=>{state.torch=!state.torch;settings()};$('instructions').onclick=help
 }
-const vrHelp='<p><b>Quest controllers</b><br>Left stick to walk, right stick to turn. Trigger to use a console or menu. A toggles the light. B opens the menu. Choose a song before entering VR, then open Time &amp; audio to control playback.</p><p><b>Hand tracking</b><br>Hold a left index pinch to walk where you look. Point and pinch with your right hand to select. Touch your left thumb to your middle finger to open the menu.</p>'
+const vrHelp='<p><b>Quest controllers</b><br>Left stick to walk, right stick to turn. Trigger to use a console or menu. A toggles the light. B opens the menu. Choose a song before entering VR, or select Choose/change song in the VR Time &amp; audio menu to return to the browser picker.</p><p><b>Hand tracking</b><br>Hold a left index pinch to walk where you look. Point and pinch with your right hand to select. The menu opens when you enter VR. Touch either thumb to its middle finger to toggle it.</p>'
 function help(){show('Controls','<p><b>Desktop</b><br>WASD to walk, drag or use arrow keys to look, Shift to run, F for flashlight and M to travel. Press T for time and P for music.</p><p><b>Mobile</b><br>Move with the left joystick and swipe elsewhere to look around.</p><p>Approach a glowing diamond and tap the prompt or press E to use it.</p>'+vrHelp)}
 $('close').onclick=()=>panel.close();panel.onclick=e=>{if(e.target===panel){let b=panel.getBoundingClientRect();if(e.clientX<b.left||e.clientX>b.right||e.clientY<b.top||e.clientY>b.bottom)panel.close()}}
 $('travel').onclick=travel;$('help').onclick=help;$('adjust').onclick=settings
@@ -155,10 +155,10 @@ function update(dt,frame){
 }
 goto(0);cam.position.y=1.62
 const renderer=start(update)
-vr=setupXR(renderer,{goto,use,action:()=>label(near),snap:()=>turnMode==='Snap',sound:player.sound,player,day,formatTime,reset,exit:()=>{cam.position.set(0,1.62,0);cam.rotation.set(pitch,0,0);resize()}})
+vr=setupXR(renderer,{goto,use,action:()=>label(near),snap:()=>turnMode==='Snap',sound:player.sound,player,day,formatTime,reset,chooseMusic:()=>audioPanel(show),exit:()=>{cam.position.set(0,1.62,0);cam.rotation.set(pitch,0,0);resize()}})
 $('vr').onclick=async()=>{
  if(renderer&&navigator.xr){
-  try{await vr.enter();return}catch(e){if(e.name==='NotAllowedError'){toast('VR permission was declined');return}}
+  try{panel.close();await vr.enter();return}catch(e){if(e.name==='NotAllowedError'){toast('VR permission was declined');return}}
  }
  show('Enter VR','<p>Open this page directly in Quest Browser or another WebXR headset browser and choose <b>Enter VR</b>.</p>'+vrHelp+'<button id="copy">Copy link</button>')
  $('copy').onclick=async()=>{try{await navigator.clipboard.writeText(location.href);$('copy').textContent='Link copied'}catch{$('copy').textContent=location.host}}
diff --git a/dist/player.js b/dist/player.js
index 79c01e5..b4facb1 100644
--- a/dist/player.js
+++ b/dist/player.js
@@ -12,7 +12,10 @@ function toggleLoons(){
 const song=new Audio()
 song.loop=true
 song.preload='metadata'
-let fileURL='',name='',error='',ac,ambience,source,level,playingWind=false,windLevel=.34,volume=.55
+song.setAttribute('playsinline','')
+song.hidden=true
+document.body.appendChild(song)
+let fileURL='',name='',error='',ac,ambience,playingWind=false,windLevel=.34,volume=.55
 const $=id=>document.getElementById(id)
 function context(){
  if(!ac)ac=new AudioContext()
@@ -39,8 +42,7 @@ function sound(){
 }
 function setVolume(x){
  volume=Math.min(1,Math.max(0,x))
- if(level)level.gain.setTargetAtTime(volume,ac.currentTime,.035)
- else song.volume=volume
+ song.volume=volume
  refresh()
 }
 function unload(){
@@ -56,14 +58,7 @@ async function playback(){
  const id=fileURL
  error=''
  try{
-  if(window.AudioContext){
-   const ctx=context()
-   if(!source){
-    level=ctx.createGain();level.gain.value=volume
-    source=ctx.createMediaElementSource(song)
-    source.connect(level);level.connect(ctx.destination);song.volume=1
-   }
-  }else song.volume=volume
+  song.volume=volume
   await song.play()
  }catch(e){
   if(id!==fileURL||e.name==='AbortError')return
@@ -97,7 +92,7 @@ function refresh(){
  $('fileName').title=name
  $('musicError').hidden=!error;$('musicError').textContent=error
  $('playback').hidden=!fileURL
- $('chooseAudio').textContent=fileURL?'Change song':'Choose audio file'
+ $('fileName').textContent=name||'No song selected'
  $('play').textContent=playing?'Pause':'Play'
  $('repeat').setAttribute('aria-pressed',song.loop)
  $('repeat').textContent=song.loop?'Loop on':'Loop off'
@@ -116,11 +111,13 @@ function refresh(){
 song.addEventListener('timeupdate',progress)
 for(let event of ['play','pause','ended','loadedmetadata','durationchange'])song.addEventListener(event,refresh)
 song.addEventListener('error',()=>{if(fileURL&&song.error){error='This file could not play. Try a local MP3 or WAV file.';refresh()}})
-window.addEventListener('pagehide',e=>{if(!e.persisted&&fileURL)unload()})
+// The browser releases local object URLs on document destruction.
 export function audioPanel(show){
  show('Music & ambience',`
   <div id="fileName"></div>
-  <input id="audioFile" type="file" accept="audio/*,.mp3,.wav,.m4a,.ogg,.flac,.aac" hidden>
+  <label for="audioFile" class="fileLabel">Choose an MP3 or audio file</label>
+  <input id="audioFile" type="file" accept="audio/*,.mp3,.wav,.m4a,.ogg,.flac,.aac" aria-label="Choose an audio file">
+  <button id="browseAll" type="button">Browse all files</button>
   <div id="playback">
    <input type="range" id="seek" min="0" max="1000" value="0" aria-label="Song position">
    <div class="edges"><small id="elapsed"></small><small id="duration"></small></div>
@@ -129,15 +126,21 @@ export function audioPanel(show){
    <input type="range" id="volume" min="0" max="100">
   </div>
   <div role="status" id="musicError"></div>
-  <button id="chooseAudio"></button>
-  <small class="note">Your file stays on this device. Select it before entering VR.</small>
+  <button id="returnVR" type="button">Enter VR</button>
+  <small class="note">Your file stays on this device. Choose a song here, press Play if needed, then Enter VR. If the audio picker filters out your MP3, use Browse all files.</small>
   <div class="split"><label for="waves">Wind & surf <output id="waveVal"></output></label><button id="surf"></button></div>
   <input type="range" id="waves" min="0" max="100">
   <div class="split"><label for="loonVolume">Loon calls <output id="loonVal"></output></label><button id="loon" aria-label="Loon calls"></button></div>
   <input type="range" id="loonVolume" min="0" max="100">
   <small id="loonStatus" role="status"></small>`)
- $('chooseAudio').onclick=()=>$('audioFile').click()
+ $('browseAll').onclick=()=>{
+  const input=$('audioFile')
+  input.removeAttribute('accept')
+  input.click()
+ }
+ $('returnVR').onclick=()=>document.getElementById('vr').click()
  $('audioFile').onchange=e=>{choose(e.target.files[0]);e.target.value=''}
+ if(!navigator.xr)$('returnVR').hidden=true
  $('play').onclick=playback
  $('repeat').onclick=()=>{song.loop=!song.loop;refresh()}
  $('removeSong').onclick=unload
diff --git a/dist/style.css b/dist/style.css
index 9cd97e3..23bd21d 100644
--- a/dist/style.css
+++ b/dist/style.css
@@ -86,3 +86,10 @@ input[type=range]{display:block;width:100%;margin:0;accent-color:#f6d89f;cursor:
 @media(max-width:350px){h1{font-size:17px}#place{font-size:10px}nav{gap:3px}nav button{min-width:36px;height:37px}}
 @media(max-height:495px){#panel.timePanel{bottom:10px;padding:17px 23px}#clockReadout{top:16px}#panel.timePanel h2{margin-bottom:5px}}
 
+
+/* Native file controls remain directly tappable in the flat Quest browser. */
+#content #audioFile{display:block;width:100%;min-height:46px;border:1px solid #d7d1b5;border-radius:11px;padding:7px;color:#e9f1f5;background:#223846;font:14px system-ui;touch-action:manipulation}
+#content #audioFile::file-selector-button{background:#fae4b8;color:#142433;border:0;border-radius:7px;padding:8px 10px;margin-right:8px;font:600 13px system-ui}
+#content #browseAll,#content #returnVR{justify-content:center}
+#panel{overflow-y:auto;max-height:calc(100% - 20px)}
+#panel[open]{z-index:30}
diff --git a/dist/vr.js b/dist/vr.js
index cb9dfb7..d0f861e 100644
--- a/dist/vr.js
+++ b/dist/vr.js
@@ -21,10 +21,14 @@ function updateHand(hand,src,frame,space){
  let poses={}
  for(let [name,joint] of src.hand){
   let p=frame.getJointPose(joint,space)
-  if(!p){hand.visible=false;return null}
+  if(!p)continue
   poses[name]=new V().copy(p.transform.position)
  }
- hand.visible=true
+ // Individual joints can briefly disappear on Quest. Gesture tracking still works
+ // from visible fingertips even when there are too few joints to draw a glove.
+ const complete=poses.wrist&&joints.every(f=>f.every(j=>poses[j]))
+ hand.visible=!!complete
+ if(!complete)return poses
  let temp=new T.Object3D(),idx=0
  function segment(a,b,r,color,wide=1,orientation){
   let d=new V().subVectors(b,a)
@@ -60,7 +64,7 @@ function panel(w,h,W,H){
 export function setupXR(renderer,api){
  if(!renderer)return {active:()=>false}
  const xr=renderer.xr,inputs=[makeInput(),makeInput()],menu=panel(1.04,1.18,800,910),hint=panel(.88,.115,880,115)
- let audioPage=false,hover=-1,prev='',stamp='',visible=false,session,entries=[],initialized=false,offset=new V()
+ let audioPage=false,hover=-1,prev='',stamp='',visible=false,session,entries=[],initialized=false,firstMenu=true,pickMusic=false,offset=new V()
  const ray=new T.Raycaster()
  function place(obj,pos,rot,dist,down){
   obj.position.copy(pos).addScaledVector(forward.clone().applyQuaternion(rot),dist)
@@ -79,7 +83,7 @@ export function setupXR(renderer,api){
     [day.cycle?'Pause cycle':'Run 15 min cycle',()=>day.cycle=day.cycle?0:15,true],
     [player.wind?'Mute wind & surf':'Wind & surf',player.sound,true],
     [player.loaded?(player.playing?'Pause music':'Play music'):'No song selected',()=>player.loaded&&player.playback(),true],
-    [player.loaded?'Volume '+player.volume+'%':'Choose before VR',()=>{},true],
+    ['Choose/change song',()=>{pickMusic=true;session.end()}],
     ['Volume −',()=>player.adjust(-.1),true],['Volume +',()=>player.adjust(.1),true],
     ['Back',()=>audioPage=false,true],[player.calling?'Mute loons':'Loon calls',player.toggleLoons,true]]
   }
@@ -119,22 +123,30 @@ export function setupXR(renderer,api){
   }
   let look=forward.clone().applyQuaternion(rot)
   head=Math.atan2(-look.x,-look.z)
+  if(firstMenu){firstMenu=false;menu.obj.visible=visible=true;place(menu.obj,pos,rot,1.48,.06);paint()}
   let nextHover=-1
   inputs.forEach(i=>i.group.visible=false)
   for(let src of session.inputSources){
    if(!['left','right'].includes(src.handedness))continue
    let left=src.handedness==='left',s=inputs[left?0:1]
    let pointer=frame.getPose(src.targetRaySpace,ref)
-   if(!pointer)continue
+   if(!pointer&&!src.hand)continue
    s.group.visible=true;s.controller.visible=false;s.hand.visible=false
-   let origin=new V().copy(pointer.transform.position),dir=forward.clone().applyQuaternion(new Q().copy(pointer.transform.orientation)),select=false,toggle=false
+   let origin=pointer?new V().copy(pointer.transform.position):pos.clone(),dir=pointer?forward.clone().applyQuaternion(new Q().copy(pointer.transform.orientation)):look.clone(),select=false,toggle=false
    if(src.hand){
     let p=updateHand(s.hand,src,frame,ref)
-    if(!p)continue
-    let pinched=p['thumb-tip'].distanceTo(p['index-finger-tip'])<(s.pinch?.035:.021)
-    let middle=p['thumb-tip'].distanceTo(p['middle-finger-tip'])<(s.menu?.039:.023)
-    if(left){toggle=middle&&!s.menu;if(pinched&&!middle&&!visible)z=-.91}
-    else select=pinched&&!s.pinch
+    const thumb=p['thumb-tip'],index=p['index-finger-tip'],mid=p['middle-finger-tip']
+    if(!pointer&&index){
+     origin.copy(index)
+     const base=p['index-finger-phalanx-proximal']
+     if(base&&index.distanceTo(base)>.005)dir.subVectors(index,base).normalize()
+    }
+    let pinched=!!(thumb&&index&&thumb.distanceTo(index)<(s.pinch?.043:.027))
+    let middle=!!(thumb&&mid&&thumb.distanceTo(mid)<(s.menu?.048:.029))
+    if(pinched&&middle){if(thumb.distanceTo(index)<thumb.distanceTo(mid))middle=false;else pinched=false}
+    toggle=middle&&!s.menu
+    if(left){if(pinched&&!middle&&!visible)z=-.91}
+    else select=pinched&&!s.pinch&&!middle
     s.pinch=pinched;s.menu=middle
    }else if(src.gamepad){
     let grip=src.gripSpace&&frame.getPose(src.gripSpace,ref)
@@ -160,7 +172,7 @@ export function setupXR(renderer,api){
    s.rod.position.copy(origin).addScaledVector(dir,dist*.5);s.rod.scale.y=dist;s.rod.quaternion.setFromUnitVectors(up,dir)
    s.tip.position.copy(origin).addScaledVector(dir,dist-.009);s.tip.renderOrder=12;s.tip.material.depthTest=false;s.tip.material.transparent=true
    if(select){
-    if(visible){if(idx!==-1){let item=entries[idx];if(!item[2])close();item[1]()}}
+    if(visible){if(idx!==-1&&entries[idx]){let item=entries[idx];if(!item[2])close();item[1]()}}
     else api.use()
    }
   }
@@ -176,7 +188,7 @@ export function setupXR(renderer,api){
   turn+=manual;manual=0
   return {x,z,turn,head}
  }
- xr.addEventListener('sessionend',()=>{inputs.forEach(s=>s.group.visible=false);hint.obj.visible=false;close();initialized=false;api.exit();api.reset()})
+ xr.addEventListener('sessionend',()=>{inputs.forEach(s=>s.group.visible=false);hint.obj.visible=false;close();initialized=false;firstMenu=true;api.exit();api.reset();if(pickMusic){pickMusic=false;api.chooseMusic?.()}})
  return {active:()=>xr.isPresenting,tick,clock(){
   let pose=xr.getCamera()
   visible=menu.obj.visible=audioPage=true
VESPER_AUDIO_PATCH
git apply <<'VESPER_AUDIO_PATCH'
diff --git a/dist/main.js b/dist/main.js
index ad81750..968daec 100644
--- a/dist/main.js
+++ b/dist/main.js
@@ -38,7 +38,7 @@ function compass(){
 }
 function toast(s){$('toast').textContent=s;$('toast').style.opacity=1;clearTimeout(toastTimer);toastTimer=setTimeout(()=>$('toast').style.opacity=0,2100)}
 function reset(){keys={};stick=[0,0];look=stickId=null;$('stick').firstElementChild.style.transform=''}
-function show(title,content){reset();panel.classList.remove('timePanel');$('heading').textContent=title;$('content').innerHTML=content;if(!panel.open)panel.showModal()}
+function show(title,content){reset();panel.classList.remove('timePanel');$('heading').textContent=title;$('content').innerHTML=content;if(!panel.open){try{panel.showModal()}catch{panel.setAttribute('open','')}}}
 function goto(i){
  let [name,x,z,h,a]=destinations[i]
  floor=h;yaw=a;pitch=-.066;rig.position.set(x,h,z);rig.rotation.y=a;cam.rotation.x=pitch;reset();panel.close()
@@ -78,7 +78,7 @@ function settings(){
  $('clockLink').onclick=clockPanel;$('audioLink').onclick=()=>audioPanel(show)
  $('home').onclick=()=>goto(0);$('flash').onclick=()=>{state.torch=!state.torch;settings()};$('instructions').onclick=help
 }
-const vrHelp='<p><b>Quest controllers</b><br>Left stick to walk, right stick to turn. Trigger to use a console or menu. A toggles the light. B opens the menu. Choose a song before entering VR, then open Time &amp; audio to control playback.</p><p><b>Hand tracking</b><br>Hold a left index pinch to walk where you look. Point and pinch with your right hand to select. Touch your left thumb to your middle finger to open the menu.</p>'
+const vrHelp='<p><b>Quest controllers</b><br>Left stick to walk, right stick to turn. Trigger to use a console or menu. A toggles the light. B opens the menu. Choose a song before entering VR, or select Choose/change song in the VR Time &amp; audio menu to return to the browser picker.</p><p><b>Hand tracking</b><br>Hold a left index pinch to walk where you look. Point and pinch with your right hand to select. The menu opens when you enter VR. Touch either thumb to its middle finger to toggle it.</p>'
 function help(){show('Controls','<p><b>Desktop</b><br>WASD to walk, drag or use arrow keys to look, Shift to run, F for flashlight and M to travel. Press T for time and P for music.</p><p><b>Mobile</b><br>Move with the left joystick and swipe elsewhere to look around.</p><p>Approach a glowing diamond and tap the prompt or press E to use it.</p>'+vrHelp)}
 $('close').onclick=()=>panel.close();panel.onclick=e=>{if(e.target===panel){let b=panel.getBoundingClientRect();if(e.clientX<b.left||e.clientX>b.right||e.clientY<b.top||e.clientY>b.bottom)panel.close()}}
 $('travel').onclick=travel;$('help').onclick=help;$('adjust').onclick=settings
@@ -155,10 +155,10 @@ function update(dt,frame){
 }
 goto(0);cam.position.y=1.62
 const renderer=start(update)
-vr=setupXR(renderer,{goto,use,action:()=>label(near),snap:()=>turnMode==='Snap',sound:player.sound,player,day,formatTime,reset,exit:()=>{cam.position.set(0,1.62,0);cam.rotation.set(pitch,0,0);resize()}})
+vr=setupXR(renderer,{goto,use,action:()=>label(near),snap:()=>turnMode==='Snap',sound:player.sound,player,day,formatTime,reset,chooseMusic:()=>audioPanel(show),exit:()=>{cam.position.set(0,1.62,0);cam.rotation.set(pitch,0,0);resize()}})
 $('vr').onclick=async()=>{
  if(renderer&&navigator.xr){
-  try{await vr.enter();return}catch(e){if(e.name==='NotAllowedError'){toast('VR permission was declined');return}}
+  try{panel.close();await vr.enter();return}catch(e){if(e.name==='NotAllowedError'){toast('VR permission was declined');return}}
  }
  show('Enter VR','<p>Open this page directly in Quest Browser or another WebXR headset browser and choose <b>Enter VR</b>.</p>'+vrHelp+'<button id="copy">Copy link</button>')
  $('copy').onclick=async()=>{try{await navigator.clipboard.writeText(location.href);$('copy').textContent='Link copied'}catch{$('copy').textContent=location.host}}
diff --git a/dist/player.js b/dist/player.js
index 79c01e5..b4facb1 100644
--- a/dist/player.js
+++ b/dist/player.js
@@ -12,7 +12,10 @@ function toggleLoons(){
 const song=new Audio()
 song.loop=true
 song.preload='metadata'
-let fileURL='',name='',error='',ac,ambience,source,level,playingWind=false,windLevel=.34,volume=.55
+song.setAttribute('playsinline','')
+song.hidden=true
+document.body.appendChild(song)
+let fileURL='',name='',error='',ac,ambience,playingWind=false,windLevel=.34,volume=.55
 const $=id=>document.getElementById(id)
 function context(){
  if(!ac)ac=new AudioContext()
@@ -39,8 +42,7 @@ function sound(){
 }
 function setVolume(x){
  volume=Math.min(1,Math.max(0,x))
- if(level)level.gain.setTargetAtTime(volume,ac.currentTime,.035)
- else song.volume=volume
+ song.volume=volume
  refresh()
 }
 function unload(){
@@ -56,14 +58,7 @@ async function playback(){
  const id=fileURL
  error=''
  try{
-  if(window.AudioContext){
-   const ctx=context()
-   if(!source){
-    level=ctx.createGain();level.gain.value=volume
-    source=ctx.createMediaElementSource(song)
-    source.connect(level);level.connect(ctx.destination);song.volume=1
-   }
-  }else song.volume=volume
+  song.volume=volume
   await song.play()
  }catch(e){
   if(id!==fileURL||e.name==='AbortError')return
@@ -97,7 +92,7 @@ function refresh(){
  $('fileName').title=name
  $('musicError').hidden=!error;$('musicError').textContent=error
  $('playback').hidden=!fileURL
- $('chooseAudio').textContent=fileURL?'Change song':'Choose audio file'
+ $('fileName').textContent=name||'No song selected'
  $('play').textContent=playing?'Pause':'Play'
  $('repeat').setAttribute('aria-pressed',song.loop)
  $('repeat').textContent=song.loop?'Loop on':'Loop off'
@@ -116,11 +111,13 @@ function refresh(){
 song.addEventListener('timeupdate',progress)
 for(let event of ['play','pause','ended','loadedmetadata','durationchange'])song.addEventListener(event,refresh)
 song.addEventListener('error',()=>{if(fileURL&&song.error){error='This file could not play. Try a local MP3 or WAV file.';refresh()}})
-window.addEventListener('pagehide',e=>{if(!e.persisted&&fileURL)unload()})
+// The browser releases local object URLs on document destruction.
 export function audioPanel(show){
  show('Music & ambience',`
   <div id="fileName"></div>
-  <input id="audioFile" type="file" accept="audio/*,.mp3,.wav,.m4a,.ogg,.flac,.aac" hidden>
+  <label for="audioFile" class="fileLabel">Choose an MP3 or audio file</label>
+  <input id="audioFile" type="file" accept="audio/*,.mp3,.wav,.m4a,.ogg,.flac,.aac" aria-label="Choose an audio file">
+  <button id="browseAll" type="button">Browse all files</button>
   <div id="playback">
    <input type="range" id="seek" min="0" max="1000" value="0" aria-label="Song position">
    <div class="edges"><small id="elapsed"></small><small id="duration"></small></div>
@@ -129,15 +126,21 @@ export function audioPanel(show){
    <input type="range" id="volume" min="0" max="100">
   </div>
   <div role="status" id="musicError"></div>
-  <button id="chooseAudio"></button>
-  <small class="note">Your file stays on this device. Select it before entering VR.</small>
+  <button id="returnVR" type="button">Enter VR</button>
+  <small class="note">Your file stays on this device. Choose a song here, press Play if needed, then Enter VR. If the audio picker filters out your MP3, use Browse all files.</small>
   <div class="split"><label for="waves">Wind & surf <output id="waveVal"></output></label><button id="surf"></button></div>
   <input type="range" id="waves" min="0" max="100">
   <div class="split"><label for="loonVolume">Loon calls <output id="loonVal"></output></label><button id="loon" aria-label="Loon calls"></button></div>
   <input type="range" id="loonVolume" min="0" max="100">
   <small id="loonStatus" role="status"></small>`)
- $('chooseAudio').onclick=()=>$('audioFile').click()
+ $('browseAll').onclick=()=>{
+  const input=$('audioFile')
+  input.removeAttribute('accept')
+  input.click()
+ }
+ $('returnVR').onclick=()=>document.getElementById('vr').click()
  $('audioFile').onchange=e=>{choose(e.target.files[0]);e.target.value=''}
+ if(!navigator.xr)$('returnVR').hidden=true
  $('play').onclick=playback
  $('repeat').onclick=()=>{song.loop=!song.loop;refresh()}
  $('removeSong').onclick=unload
diff --git a/dist/style.css b/dist/style.css
index 9cd97e3..23bd21d 100644
--- a/dist/style.css
+++ b/dist/style.css
@@ -86,3 +86,10 @@ input[type=range]{display:block;width:100%;margin:0;accent-color:#f6d89f;cursor:
 @media(max-width:350px){h1{font-size:17px}#place{font-size:10px}nav{gap:3px}nav button{min-width:36px;height:37px}}
 @media(max-height:495px){#panel.timePanel{bottom:10px;padding:17px 23px}#clockReadout{top:16px}#panel.timePanel h2{margin-bottom:5px}}
 
+
+/* Native file controls remain directly tappable in the flat Quest browser. */
+#content #audioFile{display:block;width:100%;min-height:46px;border:1px solid #d7d1b5;border-radius:11px;padding:7px;color:#e9f1f5;background:#223846;font:14px system-ui;touch-action:manipulation}
+#content #audioFile::file-selector-button{background:#fae4b8;color:#142433;border:0;border-radius:7px;padding:8px 10px;margin-right:8px;font:600 13px system-ui}
+#content #browseAll,#content #returnVR{justify-content:center}
+#panel{overflow-y:auto;max-height:calc(100% - 20px)}
+#panel[open]{z-index:30}
diff --git a/dist/vr.js b/dist/vr.js
index cb9dfb7..d0f861e 100644
--- a/dist/vr.js
+++ b/dist/vr.js
@@ -21,10 +21,14 @@ function updateHand(hand,src,frame,space){
  let poses={}
  for(let [name,joint] of src.hand){
   let p=frame.getJointPose(joint,space)
-  if(!p){hand.visible=false;return null}
+  if(!p)continue
   poses[name]=new V().copy(p.transform.position)
  }
- hand.visible=true
+ // Individual joints can briefly disappear on Quest. Gesture tracking still works
+ // from visible fingertips even when there are too few joints to draw a glove.
+ const complete=poses.wrist&&joints.every(f=>f.every(j=>poses[j]))
+ hand.visible=!!complete
+ if(!complete)return poses
  let temp=new T.Object3D(),idx=0
  function segment(a,b,r,color,wide=1,orientation){
   let d=new V().subVectors(b,a)
@@ -60,7 +64,7 @@ function panel(w,h,W,H){
 export function setupXR(renderer,api){
  if(!renderer)return {active:()=>false}
  const xr=renderer.xr,inputs=[makeInput(),makeInput()],menu=panel(1.04,1.18,800,910),hint=panel(.88,.115,880,115)
- let audioPage=false,hover=-1,prev='',stamp='',visible=false,session,entries=[],initialized=false,offset=new V()
+ let audioPage=false,hover=-1,prev='',stamp='',visible=false,session,entries=[],initialized=false,firstMenu=true,pickMusic=false,offset=new V()
  const ray=new T.Raycaster()
  function place(obj,pos,rot,dist,down){
   obj.position.copy(pos).addScaledVector(forward.clone().applyQuaternion(rot),dist)
@@ -79,7 +83,7 @@ export function setupXR(renderer,api){
     [day.cycle?'Pause cycle':'Run 15 min cycle',()=>day.cycle=day.cycle?0:15,true],
     [player.wind?'Mute wind & surf':'Wind & surf',player.sound,true],
     [player.loaded?(player.playing?'Pause music':'Play music'):'No song selected',()=>player.loaded&&player.playback(),true],
-    [player.loaded?'Volume '+player.volume+'%':'Choose before VR',()=>{},true],
+    ['Choose/change song',()=>{pickMusic=true;session.end()}],
     ['Volume −',()=>player.adjust(-.1),true],['Volume +',()=>player.adjust(.1),true],
     ['Back',()=>audioPage=false,true],[player.calling?'Mute loons':'Loon calls',player.toggleLoons,true]]
   }
@@ -119,22 +123,30 @@ export function setupXR(renderer,api){
   }
   let look=forward.clone().applyQuaternion(rot)
   head=Math.atan2(-look.x,-look.z)
+  if(firstMenu){firstMenu=false;menu.obj.visible=visible=true;place(menu.obj,pos,rot,1.48,.06);paint()}
   let nextHover=-1
   inputs.forEach(i=>i.group.visible=false)
   for(let src of session.inputSources){
    if(!['left','right'].includes(src.handedness))continue
    let left=src.handedness==='left',s=inputs[left?0:1]
    let pointer=frame.getPose(src.targetRaySpace,ref)
-   if(!pointer)continue
+   if(!pointer&&!src.hand)continue
    s.group.visible=true;s.controller.visible=false;s.hand.visible=false
-   let origin=new V().copy(pointer.transform.position),dir=forward.clone().applyQuaternion(new Q().copy(pointer.transform.orientation)),select=false,toggle=false
+   let origin=pointer?new V().copy(pointer.transform.position):pos.clone(),dir=pointer?forward.clone().applyQuaternion(new Q().copy(pointer.transform.orientation)):look.clone(),select=false,toggle=false
    if(src.hand){
     let p=updateHand(s.hand,src,frame,ref)
-    if(!p)continue
-    let pinched=p['thumb-tip'].distanceTo(p['index-finger-tip'])<(s.pinch?.035:.021)
-    let middle=p['thumb-tip'].distanceTo(p['middle-finger-tip'])<(s.menu?.039:.023)
-    if(left){toggle=middle&&!s.menu;if(pinched&&!middle&&!visible)z=-.91}
-    else select=pinched&&!s.pinch
+    const thumb=p['thumb-tip'],index=p['index-finger-tip'],mid=p['middle-finger-tip']
+    if(!pointer&&index){
+     origin.copy(index)
+     const base=p['index-finger-phalanx-proximal']
+     if(base&&index.distanceTo(base)>.005)dir.subVectors(index,base).normalize()
+    }
+    let pinched=!!(thumb&&index&&thumb.distanceTo(index)<(s.pinch?.043:.027))
+    let middle=!!(thumb&&mid&&thumb.distanceTo(mid)<(s.menu?.048:.029))
+    if(pinched&&middle){if(thumb.distanceTo(index)<thumb.distanceTo(mid))middle=false;else pinched=false}
+    toggle=middle&&!s.menu
+    if(left){if(pinched&&!middle&&!visible)z=-.91}
+    else select=pinched&&!s.pinch&&!middle
     s.pinch=pinched;s.menu=middle
    }else if(src.gamepad){
     let grip=src.gripSpace&&frame.getPose(src.gripSpace,ref)
@@ -160,7 +172,7 @@ export function setupXR(renderer,api){
    s.rod.position.copy(origin).addScaledVector(dir,dist*.5);s.rod.scale.y=dist;s.rod.quaternion.setFromUnitVectors(up,dir)
    s.tip.position.copy(origin).addScaledVector(dir,dist-.009);s.tip.renderOrder=12;s.tip.material.depthTest=false;s.tip.material.transparent=true
    if(select){
-    if(visible){if(idx!==-1){let item=entries[idx];if(!item[2])close();item[1]()}}
+    if(visible){if(idx!==-1&&entries[idx]){let item=entries[idx];if(!item[2])close();item[1]()}}
     else api.use()
    }
   }
@@ -176,7 +188,7 @@ export function setupXR(renderer,api){
   turn+=manual;manual=0
   return {x,z,turn,head}
  }
- xr.addEventListener('sessionend',()=>{inputs.forEach(s=>s.group.visible=false);hint.obj.visible=false;close();initialized=false;api.exit();api.reset()})
+ xr.addEventListener('sessionend',()=>{inputs.forEach(s=>s.group.visible=false);hint.obj.visible=false;close();initialized=false;firstMenu=true;api.exit();api.reset();if(pickMusic){pickMusic=false;api.chooseMusic?.()}})
  return {active:()=>xr.isPresenting,tick,clock(){
   let pose=xr.getCamera()
   visible=menu.obj.visible=audioPage=true
VESPER_AUDIO_PATCH

# Wrist controls and meadow atmosphere.
git apply <<'VESPER_WRIST'
diff --git a/dist/asset-material.js b/dist/asset-material.js
index 44c7d00..bdde232 100644
--- a/dist/asset-material.js
+++ b/dist/asset-material.js
@@ -6,7 +6,7 @@ export function assetMaterial(asset,uniforms,group=0){
  void main(){st=uv;yy=position.y;wp=(modelMatrix*vec4(position,1.)).xyz;nrm=normalize(mat3(modelMatrix)*normal);gl_Position=projectionMatrix*viewMatrix*vec4(wp,1.);}`,
  fragmentShader:`varying vec2 st;varying vec3 wp,nrm;varying float yy;
  uniform sampler2D albedo,detailNormal,materialMap,depthMap;uniform vec3 tint,haze,dir,beam;uniform vec2 lit;
- uniform float lamp,lamps,warm,shadowStrength,glowPower,lampGroup;
+ uniform float night,lamp,lamps,warm,shadowStrength,glowPower,lampGroup;
  ${shadowGLSL}
  void main(){
  #ifdef TIDAL_MIRROR
@@ -32,7 +32,7 @@ export function assetMaterial(asset,uniforms,group=0){
  float glass=step(.30,yy)*step(yy,.74)*smoothstep(.04,.25,tex.r-tex.b)*smoothstep(.22,.65,tex.r);
  if(lampGroup>.5)c+=glass*vec3(1.,.56,.19)*lamps*(lampGroup<1.5?lit.x:lit.y)*.95;
  float low=1.-smoothstep(0.,10.,abs(wp.y));
- float fog=1.-exp(-max(d-3.,0.)*(.012+low*.007));
+ float fog=1.-exp(-max(d-3.,0.)*(.012+low*(.007+.012*night)));
  vec3 mist=haze+vec3(.39,.106,-.037)*pow(max(0.,dot(normalize(-v),dir)),13.)*warm;
  gl_FragColor=vec4(mix(c,mist,fog),1.);
  }`})
diff --git a/dist/main.js b/dist/main.js
index 968daec..803b288 100644
--- a/dist/main.js
+++ b/dist/main.js
@@ -78,7 +78,7 @@ function settings(){
  $('clockLink').onclick=clockPanel;$('audioLink').onclick=()=>audioPanel(show)
  $('home').onclick=()=>goto(0);$('flash').onclick=()=>{state.torch=!state.torch;settings()};$('instructions').onclick=help
 }
-const vrHelp='<p><b>Quest controllers</b><br>Left stick to walk, right stick to turn. Trigger to use a console or menu. A toggles the light. B opens the menu. Choose a song before entering VR, or select Choose/change song in the VR Time &amp; audio menu to return to the browser picker.</p><p><b>Hand tracking</b><br>Hold a left index pinch to walk where you look. Point and pinch with your right hand to select. The menu opens when you enter VR. Touch either thumb to its middle finger to toggle it.</p>'
+const vrHelp='<p><b>Quest controllers</b><br>Left stick to walk, right stick to turn. Trigger to use a console or menu. A toggles the light. B opens the menu. Choose a song before entering VR, or select Choose/change song in the VR Time &amp; audio menu to return to the browser picker.</p><p><b>Hand tracking</b><br>Touch your left wrist MENU with your right index finger. Touch or trace the right wrist dial with your left index finger to set the time. Midnight is at the top and noon at the bottom. Hold a left index pinch to walk where you look. Point and pinch with your right hand to select. The menu opens when you enter VR. Touch either thumb to its middle finger to toggle it.</p>'
 function help(){show('Controls','<p><b>Desktop</b><br>WASD to walk, drag or use arrow keys to look, Shift to run, F for flashlight and M to travel. Press T for time and P for music.</p><p><b>Mobile</b><br>Move with the left joystick and swipe elsewhere to look around.</p><p>Approach a glowing diamond and tap the prompt or press E to use it.</p>'+vrHelp)}
 $('close').onclick=()=>panel.close();panel.onclick=e=>{if(e.target===panel){let b=panel.getBoundingClientRect();if(e.clientX<b.left||e.clientX>b.right||e.clientY<b.top||e.clientY>b.bottom)panel.close()}}
 $('travel').onclick=travel;$('help').onclick=help;$('adjust').onclick=settings
diff --git a/dist/scene.js b/dist/scene.js
index 5fb671a..f983c13 100644
--- a/dist/scene.js
+++ b/dist/scene.js
@@ -43,7 +43,7 @@ const solid=new T.ShaderMaterial({side:T.DoubleSide,uniforms,
  void main(){vec4 p=modelMatrix*vec4(position,1.);wp=p.xyz;type=kind;col=pigment/255.;st=uv;lampPower=warmth;
  gl_Position=projectionMatrix*viewMatrix*p;}`,
  fragmentShader:`varying vec3 col; varying vec3 wp; varying float type; varying vec2 st;varying vec2 lampPower;
- uniform sampler2D depthMap,rock;uniform vec2 lit;uniform vec3 tint,haze,dir,beam;uniform float lamp,lamps,warm,shadowStrength,glowPower;
+ uniform sampler2D depthMap,rock;uniform vec2 lit;uniform vec3 tint,haze,dir,beam;uniform float night,lamp,lamps,warm,shadowStrength,glowPower;
  ${shadowGLSL}
  void main(){
  vec3 v=wp-cameraPosition;
@@ -70,7 +70,7 @@ const solid=new T.ShaderMaterial({side:T.DoubleSide,uniforms,
  c+=vec3(1.,.51,.19)*dot(lampPower,lit)*lamps;
  }
  float low=1.-smoothstep(0.,10.,abs(wp.y));
- float fog=1.-exp(-max(d-3.,0.)*(.012+low*.007));
+ float fog=1.-exp(-max(d-3.,0.)*(.012+low*(.007+.012*night)));
  if(abs(type-4.)<.1)fog=.56+.32*low;
  float facing=max(0.,dot(normalize(v),dir));
  vec3 mist=haze+vec3(.39,.106,-.037)*pow(facing,13.)*warm;
@@ -224,10 +224,40 @@ export function resize(){
  cam.aspect=w/h;cam.fov=cam.aspect<1?79:65;cam.updateProjectionMatrix()
  if(gl){if(!gl.xr.isPresenting){gl.setPixelRatio(min(devicePixelRatio,1.45)*state.quality);gl.setSize(w,h,false)}}else soft.resize()
 }
+function meadowAir(){
+ const positions=[],seeds=[]
+ for(const bed of W.beds){
+  for(let i=0;i<14;i++){
+   const plant=bed.plants[Math.floor((i+.5)*bed.plants.length/14)]
+   positions.push(plant.x,plant.y+.35+(i*.371%1)*1.2,plant.z)
+   seeds.push(i+plant.phase)
+  }
+ }
+ const geometry=new T.BufferGeometry()
+ geometry.setAttribute('position',new T.Float32BufferAttribute(positions,3))
+ geometry.setAttribute('seed',new T.Float32BufferAttribute(seeds,1))
+ const material=new T.ShaderMaterial({uniforms,transparent:true,depthWrite:false,blending:T.AdditiveBlending,
+  vertexShader:`attribute float seed;uniform float time,night;varying float alpha,afterDark;
+   void main(){
+    vec3 p=position;float t=time*.36+seed;
+    p+=vec3(.30*sin(t),.17*sin(t*.8+seed),.26*cos(t*.67));
+    vec4 eye=modelViewMatrix*vec4(p,1.);
+    gl_Position=projectionMatrix*eye;
+    gl_PointSize=clamp((10.+night*18.)/max(.5,-eye.z),1.,12.);
+    alpha=mix(.20, .17+.68*pow(.5+.5*sin(t*1.9+seed),3.),night)*(1.-smoothstep(10.,24.,-eye.z));
+    afterDark=night;
+   }`,
+  fragmentShader:`varying float alpha,afterDark;
+   void main(){float r=length(gl_PointCoord-.5)*2.;
+    gl_FragColor=vec4(mix(vec3(.75,.72,.64),vec3(.94,.83,.38),afterDark),alpha*(1.-smoothstep(.08,1.,r)));}
+   `})
+ scene.add(new T.Points(geometry,material))
+}
 export function start(update){
  const context=canvas.getContext('webgl2',{antialias:true,alpha:false,xrCompatible:true})
  if(context){
   gl=new T.WebGLRenderer({canvas,context,antialias:true});gl.xr.enabled=true;gl.xr.setFramebufferScaleFactor(.9)
+  meadowAir()
   const skyMesh=new T.Mesh(new T.SphereGeometry(238,36,18),skyMaterial);skyMesh.frustumCulled=false;skyMesh.renderOrder=-4;scene.add(skyMesh)
   for(let o of [objects[1],objects[2],...W.rotors.flatMap(a=>[a.base,a.mesh])]){
    let m=o.clone();m.matrixAutoUpdate=false;m.frustumCulled=false;scene.add(m);reflected.push([o,m])
@@ -380,7 +410,7 @@ function draw(o,view){
     continue
    }
    let low=max(0,1-abs(v[l+1])*.1)
-   let m=type===4?.56+.32*low:1-Math.exp(-max(0,dist-3)*(.012+low*.007))
+   let m=type===4?.56+.32*low:1-Math.exp(-max(0,dist-3)*(.012+low*(.007+.012*night)))
    let heat=max(0,1-abs(v[l]/dist-sx)*.95)*min(1,max(0,-v[l+2]/dist))*light.warm
    let L=state.torch?1.48/(1+.18*dist*dist):0
    let lamp=light.lamps*((state.lights?lit[l*2/3]:0)+(state.house?lit[l*2/3+1]:0))
diff --git a/dist/vr.js b/dist/vr.js
index d0f861e..5244944 100644
--- a/dist/vr.js
+++ b/dist/vr.js
@@ -65,6 +65,57 @@ export function setupXR(renderer,api){
  if(!renderer)return {active:()=>false}
  const xr=renderer.xr,inputs=[makeInput(),makeInput()],menu=panel(1.04,1.18,800,910),hint=panel(.88,.115,880,115)
  let audioPage=false,hover=-1,prev='',stamp='',visible=false,session,entries=[],initialized=false,firstMenu=true,pickMusic=false,offset=new V()
+ const menuWatch=panel(.105,.105,256,256),watch=panel(.16,.16,256,256)
+ let menuTouched=false,dialActive=false,dialMinute=-1
+ function drawWatch(w,time){
+  const g=w.ctx
+  g.clearRect(0,0,256,256);g.beginPath();g.arc(128,128,121,0,2*PI)
+  g.fillStyle='#122c36';g.fill();g.lineWidth=6;g.strokeStyle='#c6b794';g.stroke()
+  g.textAlign='center';g.textBaseline='middle';g.fillStyle='#fff1d0'
+  if(time==null){g.font='bold 44px sans-serif';g.fillText('MENU',128,128)}
+  else{
+   for(let h=0;h<24;h++){
+    const a=h*PI/12,x=Math.sin(a),y=-Math.cos(a)
+    g.beginPath();g.moveTo(128+99*x,128+99*y);g.lineTo(128+112*x,128+112*y);g.lineWidth=h%6?2:6;g.stroke()
+   }
+   const a=time*PI/720;g.beginPath();g.arc(128+101*Math.sin(a),128-101*Math.cos(a),9,0,2*PI);g.fill()
+   g.font='bold 42px sans-serif';g.fillText(api.formatTime(time),128,128)
+   g.font='18px sans-serif';for(const [v,x,y] of [['00',128,55],['06',205,128],['12',128,201],['18',52,128]])g.fillText(v,x,y)
+  }
+  w.tex.needsUpdate=true
+ }
+ drawWatch(menuWatch,null)
+ function wristControls(hands,pos){
+  let busy=false
+  for(const [side,w] of [['left',menuWatch],['right',watch]]){
+   const own=hands[side],other=hands[side==='left'?'right':'left']
+   const wrist=own?.wrist,knuckle=own?.['middle-finger-phalanx-proximal']
+   w.obj.visible=!!(wrist&&knuckle)
+   if(!w.obj.visible){if(side==='left')menuTouched=false;else dialActive=false;continue}
+   w.obj.position.copy(wrist).addScaledVector(new V().subVectors(wrist,knuckle).normalize(),.065)
+   // Face the wearer in tracking space, including after rig turns or travel.
+   const basis=new T.Matrix4().lookAt(pos,w.obj.position,up)
+   w.obj.quaternion.setFromRotationMatrix(basis)
+   const tip=other?.['index-finger-tip']
+   const local=tip?.clone().sub(w.obj.position).applyQuaternion(w.obj.quaternion.clone().invert())
+   const radius=local?Math.hypot(local.x,local.y):Infinity
+   if(side==='left'){
+    const touch=radius<(menuTouched?.073:.052)&&abs(local.z)<(menuTouched?.074:.047)
+    if(touch&&!menuTouched){if(visible)close();else{visible=menu.obj.visible=true;place(menu.obj,pos,xrHead,1.48,.06);paint()}}
+    menuTouched=touch;busy||=touch
+   }else{
+    dialActive=radius>(dialActive?.022:.034)&&radius<(dialActive?.097:.083)&&abs(local.z)<(dialActive?.075:.045)
+    if(dialActive){
+     let value=Math.round(Math.atan2(local.x,local.y)*720/(PI*5))*5
+     api.day.cycle=0;api.day.set(value);busy=true
+    }
+    const rounded=Math.floor(api.day.minutes)
+    if(rounded!==dialMinute){drawWatch(w,rounded);dialMinute=rounded}
+   }
+  }
+  return busy
+ }
+ let xrHead=new Q()
  const ray=new T.Raycaster()
  function place(obj,pos,rot,dist,down){
   obj.position.copy(pos).addScaledVector(forward.clone().applyQuaternion(rot),dist)
@@ -126,15 +177,20 @@ export function setupXR(renderer,api){
   if(firstMenu){firstMenu=false;menu.obj.visible=visible=true;place(menu.obj,pos,rot,1.48,.06);paint()}
   let nextHover=-1
   inputs.forEach(i=>i.group.visible=false)
+  const hands={}
+  for(const src of session.inputSources)if(src.hand&&['left','right'].includes(src.handedness))
+   hands[src.handedness]=updateHand(inputs[src.handedness==='left'?0:1].hand,src,frame,ref)
+  xrHead.copy(rot)
+  const wristBusy=wristControls(hands,pos)
   for(let src of session.inputSources){
    if(!['left','right'].includes(src.handedness))continue
    let left=src.handedness==='left',s=inputs[left?0:1]
    let pointer=frame.getPose(src.targetRaySpace,ref)
    if(!pointer&&!src.hand)continue
-   s.group.visible=true;s.controller.visible=false;s.hand.visible=false
+   s.group.visible=true;s.controller.visible=false;if(!src.hand)s.hand.visible=false
    let origin=pointer?new V().copy(pointer.transform.position):pos.clone(),dir=pointer?forward.clone().applyQuaternion(new Q().copy(pointer.transform.orientation)):look.clone(),select=false,toggle=false
    if(src.hand){
-    let p=updateHand(s.hand,src,frame,ref)
+    let p=hands[src.handedness]
     const thumb=p['thumb-tip'],index=p['index-finger-tip'],mid=p['middle-finger-tip']
     if(!pointer&&index){
      origin.copy(index)
@@ -162,6 +218,7 @@ export function setupXR(renderer,api){
     }
     toggle=press(5);select=press(0);s.buttons=buttons.map(b=>b.pressed)
    }
+   if(src.hand&&wristBusy){toggle=select=false;z=0}
    if(toggle){
     if(visible)close()
     else{menu.obj.visible=visible=true;place(menu.obj,pos,rot,1.48,.06);paint()}
@@ -188,7 +245,7 @@ export function setupXR(renderer,api){
   turn+=manual;manual=0
   return {x,z,turn,head}
  }
- xr.addEventListener('sessionend',()=>{inputs.forEach(s=>s.group.visible=false);hint.obj.visible=false;close();initialized=false;firstMenu=true;api.exit();api.reset();if(pickMusic){pickMusic=false;api.chooseMusic?.()}})
+ xr.addEventListener('sessionend',()=>{menuWatch.obj.visible=watch.obj.visible=menuTouched=dialActive=false;inputs.forEach(s=>s.group.visible=false);hint.obj.visible=false;close();initialized=false;firstMenu=true;api.exit();api.reset();if(pickMusic){pickMusic=false;api.chooseMusic?.()}})
  return {active:()=>xr.isPresenting,tick,clock(){
   let pose=xr.getCamera()
   visible=menu.obj.visible=audioPage=true
VESPER_WRIST

# Fit uploaded stone flights and animate the surf.
cp package/stairs.glb dist/assets/stairs.glb
git apply <<'VESPER_SURF'
diff --git a/dist/assets.js b/dist/assets.js
index 679ebaf..f81e84f 100644
--- a/dist/assets.js
+++ b/dist/assets.js
@@ -1,5 +1,5 @@
 import * as T from './three.module.min.js'
-export const assetNames=['arch','pump','turbine','lantern','bench','rubble','column','tree']
+export const assetNames=['arch','pump','turbine','lantern','bench','rubble','column','tree','stairs']
 async function decodeImage(buffer,doc,img){
  const v=doc.bufferViews[img.bufferView],blob=new Blob([buffer.slice(v.byteOffset||0,(v.byteOffset||0)+v.byteLength)],{type:img.mimeType})
  const url=URL.createObjectURL(blob),image=new Image()
diff --git a/dist/scene.js b/dist/scene.js
index f983c13..c7f20a4 100644
--- a/dist/scene.js
+++ b/dist/scene.js
@@ -1,4 +1,3 @@
-import {makePod} from './pod.js'
 import {sway} from './flowers.js'
 import {day,lighting} from './day.js'
 import * as T from './three.module.min.js'
@@ -136,7 +135,18 @@ const waterMaterial=new T.ShaderMaterial({uniforms,transparent:true,side:T.Front
  float shine=(p*p)*(p*p)*p*(.39+max(w,0.)*4.9)*glowPower;
  vec3 col=mix(haze*.92,vec3(.12,.265,.31)*tint,depth)+w*.22*tint;
  col+=beam*(shine+.19*p*glowPower);
- gl_FragColor=vec4(col,clamp(.57+w*.25+depth*.29,.32,.9));}`})
+ // Incoming swell folds around the projecting platform and leaves a mottled wash.
+ vec2 shore=max(abs(wp.xz-vec2(0.,-10.))-vec2(4.5,2.),0.);
+ float distanceToShore=length(shore);
+ float shallows=1.-smoothstep(.3,4.8,distanceToShore);
+ float phase=distanceToShore*1.65+time*1.38+.48*sin(wp.x*.81)+w*.84;
+ float crest=smoothstep(.56,.96,cos(phase));
+ float wash=shallows*(crest*.74+.18*(1.-smoothstep(.1,1.3,distanceToShore)));
+ float foam=wash*smoothstep(-.44,.24,w+.15);
+ col=mix(col,mix(haze,beam,.24),foam);
+ float veil=.12*smoothstep(18.,85.,length(wp-cameraPosition));
+ col=mix(col,haze,veil);
+ gl_FragColor=vec4(col,clamp(.57+w*.25+depth*.29+foam*.48,.32,.97));}`})
 
 const objects=[]
 function model(g,x=0,y=0,z=0){
@@ -185,6 +195,16 @@ for(const p of W.placements){
  let m=imported(p.name,assets[p.name].body,p.group)
  m.position.set(p.x,p.y,p.z);m.rotation.y=p.angle;m.scale.setScalar(p.scale)
 }
+for(const flight of W.stairways){
+ const rise=(flight.top-flight.bottom)/2,run=(flight.end-flight.start)/2
+ const shape=assets.stairs.body.clone()
+ // Normalize against the actual tread surfaces rather than the higher side stones.
+ shape.translate(0,-.052,0).scale(4/.779,rise/.415,run).rotateY(PI)
+ for(let i=0;i<2;i++){
+  const mesh=imported('stairs',shape)
+  mesh.position.set(0,flight.bottom+i*rise,flight.start+(i+.5)*run)
+ }
+}
 const turbineBaseOffset=new T.Vector3()
 for(const a of W.rotors){
  turbineBaseOffset.set(.068386*a.scale,0,0).applyAxisAngle(new T.Vector3(0,1,0),a.a)
@@ -202,8 +222,6 @@ for(const a of W.rotors){
  a.mesh.scale.setScalar(a.scale);a.mesh.rotation.order='YXZ';a.mesh.rotation.y=a.a;a.mesh.rotation.z=a.t
 }
 for(let a of W.birds)a.mesh=model(W.gull)
-const pod=makePod(uniforms)
-scene.add(pod.mesh);objects.push(pod.mesh)
 const reflected=[]
 const markers=W.stations.map(({x,y,z})=>{
  let m=new T.Group();scene.add(m);m.position.set(x,y+.24,z)
@@ -295,7 +313,6 @@ export function start(update){
    uniforms.glowPower.value=light.glow;uniforms.shadowStrength.value=light.shadow
   }
   update(dt,frame)
-  pod.swim(clock)
   for(const bed of W.beds)sway(bed,clock,state.breeze)
   for(let a of W.rotors)if(state.wind)a.mesh.rotation.z+=dt*.27
   for(let a of W.birds){a.mesh.position.set(a.x+sin(clock*.13+a.t)*9,a.y+sin(clock*.7+a.t)*.53,a.z+cos(clock*.13+a.t)*6);a.mesh.rotation.y=clock*.13+a.t;a.mesh.scale.y=.71+sin(clock*4+a.t)*.58}
@@ -524,15 +541,22 @@ class Software{
     let ry=(horizon*2-y+w*spread)|0,rx=x+Math.floor(w*17),i=j*4
     let q=(rx+ry*width)*4
     if(ry<0||ry>=y||rx<0||rx>=width)reflection=0,q=0
-    const through=px[i+3]/255
+    const shoreX=max(0,abs(X/11)-4.5),shoreZ=max(0,abs(Z/64+10)-2)
+    let foam=0
+    if(shoreX<4.8&&shoreZ<4.8){
+     const shore=Math.hypot(shoreX,shoreZ)
+     const crest=cos(shore*1.65+clock*1.38+.48*sin(X/11*.81)+w*.84)
+     foam=max(0,1-shore/4.8)*(.74*min(1,max(0,(crest-.56)/.4))+.18*max(0,1-shore/1.3))*min(1,max(0,(w+.59)/.68))
+    }
     px[i+3]=255
     let L=1-reflection
     px[i]=255*(hr*.92*(1-depth)+tx*(.12*depth+w*.22)+br*shine)*L+px[q]*reflection
     px[i+1]=255*(hg*.92*(1-depth)+ty*(.265*depth+w*.22)+bg*shine)*L+px[q+1]*reflection
     px[i+2]=255*(hb*.92*(1-depth)+tz*(.31*depth+w*.22)+bb*shine)*L+px[q+2]*reflection
-    if(through<1){
-     const f=(1-through)*(.84-.36*w)
-     px[i]*=1-f;px[i+1]*=1-f*.87;px[i+2]*=1-f*.77
+    if(foam>0){
+     px[i]+=foam*(255*(hr*.76+br*.24)-px[i])
+     px[i+1]+=foam*(255*(hg*.76+bg*.24)-px[i+1])
+     px[i+2]+=foam*(255*(hb*.76+bb*.24)-px[i+2])
     }
    }
   }
diff --git a/dist/world.js b/dist/world.js
index 2cef61b..b2bee62 100644
--- a/dist/world.js
+++ b/dist/world.js
@@ -112,11 +112,16 @@ function pave(x,z,w,d,y,step=1.36){
 }
 pave(0,12,20,24,4)
 pave(-6,-2,8,4,4);pave(6,-2,8,4,4)
-for(let i=0;i<20;i++){
- let y=4-i*.17,z=-.2-i*.4
- box(0,y*.5-.05,z,4,y+.1,.397,pick(stone))
- for(let j=-1;j<=1;j++)box(j*1.333,y-.036,z-.16,1.32,.076,.126,0xc4b8a1)
+// Dimensions follow the upper walking surface of the supplied two-flight stairs.
+export const stairways=[{start:-8,end:0,bottom:.6,top:4},{start:10,end:18.56,bottom:4,top:8.27}]
+function stairHeight(z,flight){
+ const fraction=(z-flight.start)/(flight.end-flight.start)*2
+ const section=min(1,Math.floor(fraction))
+ const tread=min(1,max(0,(fraction-section-.046)/.717))
+ return flight.bottom+(section+tread)*(flight.top-flight.bottom)/2
 }
+// Keep the surrounding ruin and flower placement reproducible.
+for(let i=0;i<20;i++)r()
 pave(0,-10,9,4,.6)
 function pillar(x,y,z,h,w=1,broken=false){
  block(x,z,w,w)
@@ -266,7 +271,6 @@ box(0,7.98,25.36,13.6,.43,13.8,iron)
 for(let j=0;j<46;j++)box(0,8.22,18.61+j*.30,13.6,.1,.292,pick([wood,0x916348,0x835d4c]))
 for(let i=0;i<22;i++){
  let z=10.2+i*.39,y=4+i*.194
- box(0,y-.062,z,3.96,.12,.39,wood)
  for(let s of [-1,1]){
   box(1.95*s,(y+3.9)/2,z,.125,y-3.8,.4,iron)
   if(i%3===0)box(1.92*s,y+.44,z,.079,.93,.079,iron)
@@ -369,11 +373,11 @@ export function ground(x,z,old){
  if(z< -11.76||z>33.64||Math.abs(x)>9.27)return null
  if(z< -8&&abs(x)>4.2)return null
  if(z< -3.64&&z>=-8&&abs(x)>1.77)return null
- if(z>=-8&&z<0&&abs(x)<1.78)return 4+.425*z
+ if(z>=-8&&z<0&&abs(x)<1.78)return stairHeight(z,stairways[0])
  if(z< -8)return .6
  if(z<10)return 4
  if(z>=18.56&&old>7.7)return abs(x)<6.34&&z<31.7?8.27:null
- if(z<18.56&&abs(x)<1.72)return 4+(z-10)*4.27/8.56
+ if(z<18.56&&abs(x)<1.72)return stairHeight(z,stairways[1])
  return 4
 }
 export function floorAt(x,z,y){
VESPER_SURF

# Directional lighting and turbine self-shadows.
git apply <<'VESPER_TURBINE'
diff --git a/dist/asset-material.js b/dist/asset-material.js
index bdde232..21d15f1 100644
--- a/dist/asset-material.js
+++ b/dist/asset-material.js
@@ -7,6 +7,19 @@ export function assetMaterial(asset,uniforms,group=0){
  fragmentShader:`varying vec2 st;varying vec3 wp,nrm;varying float yy;
  uniform sampler2D albedo,detailNormal,materialMap,depthMap;uniform vec3 tint,haze,dir,beam;uniform vec2 lit;
  uniform float night,lamp,lamps,warm,shadowStrength,glowPower,lampGroup;
+ #ifdef TURBINE
+ uniform sampler2D turbineDepth;uniform mat4 turbineProjection;uniform float mirrorSign,shadowPixel;
+ uniform vec3 zenith;
+ float visibility(vec3 world,float facing){
+  vec3 q=(turbineProjection*vec4(world,1.)).xyz;
+  vec2 pixels=q.xy/shadowPixel-.5,uv=(floor(pixels)+.5)*shadowPixel;
+  vec2 f=fract(pixels);float bias=.0025+.0025*(1.-facing);
+  vec4 depths=vec4(texture2D(turbineDepth,uv).r,texture2D(turbineDepth,uv+vec2(shadowPixel,0.)).r,
+   texture2D(turbineDepth,uv+vec2(0.,shadowPixel)).r,texture2D(turbineDepth,uv+vec2(shadowPixel)).r);
+  vec4 clear=step(depths,vec4(q.z+bias));
+  return mix(mix(clear.x,clear.y,f.x),mix(clear.z,clear.w,f.x),f.y);
+ }
+ #endif
  ${shadowGLSL}
  void main(){
  #ifdef TIDAL_MIRROR
@@ -24,6 +37,16 @@ export function assetMaterial(asset,uniforms,group=0){
  vec3 c=tex*tint*diffuse;
  float shine=pow(max(dot(n,normalize(dir+normalize(v))),0.),mix(90.,5.,mat.g))*(.045+.31*mat.b)*glowPower;
  c+=beam*shine;
+ #ifdef TURBINE
+ vec3 realP=wp*vec3(1.,mirrorSign,1.),realN=n*vec3(1.,mirrorSign,1.);
+ vec3 realV=normalize(v*vec3(1.,mirrorSign,1.));
+ float facing=max(0.,dot(realN,dir)),openSky=.5+.5*realN.y;
+ float exposed=visibility(realP,facing);
+ vec3 fill=mix(haze*.36,mix(zenith,haze,.35)*.74,openSky);
+ vec3 key=beam*glowPower*mix(.54,1.18,1.-night);
+ c=tex*(fill+key*facing*exposed);
+ c+=key*exposed*step(.001,facing)*pow(max(0.,dot(realN,normalize(dir+realV))),mix(76.,9.,mat.g))*(.055+.32*mat.b);
+ #endif
  if(abs(wp.x)<10.5&&wp.z>-12.&&wp.y>0.){
  float s=bakedShade(wp,.095);
  c*=mix(vec3(1.),vec3(.60,.68,.79),s*shadowStrength);
diff --git a/dist/scene.js b/dist/scene.js
index c7f20a4..73e1d43 100644
--- a/dist/scene.js
+++ b/dist/scene.js
@@ -1,3 +1,4 @@
+import {turbineShadow} from './turbine-shadow.js'
 import {sway} from './flowers.js'
 import {day,lighting} from './day.js'
 import * as T from './three.module.min.js'
@@ -221,6 +222,17 @@ for(const a of W.rotors){
  a.mesh.position.copy(new T.Vector3(...turbineHub).multiplyScalar(a.scale).applyAxisAngle(new T.Vector3(0,1,0),a.a)).add(a.base.position)
  a.mesh.scale.setScalar(a.scale);a.mesh.rotation.order='YXZ';a.mesh.rotation.y=a.a;a.mesh.rotation.z=a.t
 }
+for(const turbine of W.rotors){
+ const map=turbineShadow(turbine)
+ turbine.shadow=map
+ const material=assetMaterial(assets.turbine,uniforms)
+ material.defines={TURBINE:1}
+ Object.assign(material.uniforms,{turbineDepth:{value:map.texture},turbineProjection:{value:map.matrix},
+  mirrorSign:{value:1},shadowPixel:{value:1/map.size}})
+ for(const mesh of [turbine.base,turbine.mesh]){
+  mesh.material=material;mesh.userData.shadowIndex=W.rotors.indexOf(turbine)
+ }
+}
 for(let a of W.birds)a.mesh=model(W.gull)
 const reflected=[]
 const markers=W.stations.map(({x,y,z})=>{
@@ -278,7 +290,13 @@ export function start(update){
   meadowAir()
   const skyMesh=new T.Mesh(new T.SphereGeometry(238,36,18),skyMaterial);skyMesh.frustumCulled=false;skyMesh.renderOrder=-4;scene.add(skyMesh)
   for(let o of [objects[1],objects[2],...W.rotors.flatMap(a=>[a.base,a.mesh])]){
-   let m=o.clone();m.matrixAutoUpdate=false;m.frustumCulled=false;scene.add(m);reflected.push([o,m])
+   let m=o.clone()
+   if(o.userData.asset==='turbine'){
+    m.material=assetMaterial(assets.turbine,uniforms)
+    m.material.defines={TURBINE:1}
+    m.material.uniforms={...o.material.uniforms,mirrorSign:{value:-1}}
+   }
+   m.matrixAutoUpdate=false;m.frustumCulled=false;scene.add(m);reflected.push([o,m])
   }
   // Reuse the six tidal meshes. Clip their submerged bases in the mirror.
   const mirrorStone=materials.column0.clone()
@@ -296,7 +314,7 @@ export function start(update){
   let water=new T.Mesh(grid,waterMaterial);water.position.z=11;water.rotation.x=-PI/2;water.renderOrder=-1;scene.add(water)
  }else soft=new Software()
  window.addEventListener('resize',resize);resize()
- let last=0,lastMinute=-1
+ let last=0,lastMinute=-1,shadowIndex=0,firstShadows=true
  function frame(t,frame){
   if(soft){requestAnimationFrame(frameLoop);if(t-last<33)return}
   let elapsed=last?min(1,max(0,(t-last)*.001)):0,dt=min(.105,elapsed);last=t;clock+=dt
@@ -315,6 +333,12 @@ export function start(update){
   update(dt,frame)
   for(const bed of W.beds)sway(bed,clock,state.breeze)
   for(let a of W.rotors)if(state.wind)a.mesh.rotation.z+=dt*.27
+  const shadowUpdates=firstShadows?W.rotors.length:1
+  for(let i=0;i<shadowUpdates;i++){
+   W.rotors[shadowIndex].shadow.update(uniforms.dir.value)
+   shadowIndex=(shadowIndex+1)%W.rotors.length
+  }
+  firstShadows=false
   for(let a of W.birds){a.mesh.position.set(a.x+sin(clock*.13+a.t)*9,a.y+sin(clock*.7+a.t)*.53,a.z+cos(clock*.13+a.t)*6);a.mesh.rotation.y=clock*.13+a.t;a.mesh.scale.y=.71+sin(clock*4+a.t)*.58}
   markers.forEach((m,i)=>{m.position.y=W.stations[i].y+.23+sin(clock*1.7)*.068;m.rotation.y=clock})
   lights.forEach((o,i)=>{o.visible=i>2?state.house:state.lights;o.material.opacity=light.lamps;o.scale.setScalar(1.1+light.lamps*.86)})
@@ -422,12 +446,21 @@ function draw(o,view){
     let f=.67+.39*max(0,nx*sx+ny*sy+nz*sz)*light.glow+.14*max(0,ny)
     let m=1-Math.exp(-max(0,dist-3)*(.012+max(0,1-abs(wy)*.1)*.007)),L=state.torch?1.48/(1+.18*dist*dist):0
     p.r=(tx*f+L)*(1-m);p.g=(ty*f+L*.76)*(1-m);p.b=(tz*f+L*.47)*(1-m);p.f=m;p.ay=Y
+    if(o.userData.shadowIndex!==undefined){
+     const x=matrix[0]*v[l]+matrix[4]*Y+matrix[8]*v[l+2]+matrix[12]
+     const z=matrix[2]*v[l]+matrix[6]*Y+matrix[10]*v[l+2]+matrix[14]
+     const exposed=W.rotors[o.userData.shadowIndex].shadow.visibility(x,wy,z)
+     const key=exposed*max(0,nx*sx+ny*sy+nz*sz)*light.glow*(1.18-.64*light.night)
+     const sky=.5+.5*ny
+     const channel=i=>((1-sky)*light.haze[i]*.36+sky*(light.zenith[i]*.65+light.haze[i]*.35)*.74+key*light.beam[i])*(1-m)
+     p.r=channel(0);p.g=channel(1);p.b=channel(2)
+    }
     p.u=uv[l*2/3]*512;p.v=uv[l*2/3+1]*512
     if(p.z>=.055)count++
     continue
    }
    let low=max(0,1-abs(v[l+1])*.1)
-   let m=type===4?.56+.32*low:1-Math.exp(-max(0,dist-3)*(.012+low*(.007+.012*night)))
+   let m=type===4?.56+.32*low:1-Math.exp(-max(0,dist-3)*(.012+low*(.007+.012*light.night)))
    let heat=max(0,1-abs(v[l]/dist-sx)*.95)*min(1,max(0,-v[l+2]/dist))*light.warm
    let L=state.torch?1.48/(1+.18*dist*dist):0
    let lamp=light.lamps*((state.lights?lit[l*2/3]:0)+(state.house?lit[l*2/3+1]:0))
diff --git a/dist/turbine-shadow.js b/dist/turbine-shadow.js
new file mode 100644
index 0000000..366719e
--- /dev/null
+++ b/dist/turbine-shadow.js
@@ -0,0 +1,60 @@
+// Small light-space depth maps shared by both eyes and the water reflection.
+// Cache the stationary tower. Only the rotor needs redrawing as the blades turn.
+import * as T from './three.module.min.js'
+const size=160,span=1.24
+const up=new T.Vector3(0,1,0)
+function raster(geometry,matrix,depth){
+ const src=geometry.attributes.position.array,m=matrix.elements
+ const x=new Float64Array(3),y=new Float64Array(3),z=new Float64Array(3)
+ for(let i=0;i<src.length;i+=9){
+  for(let j=0;j<3;j++){
+   const k=i+3*j,a=src[k],b=src[k+1],c=src[k+2]
+   x[j]=(m[0]*a+m[4]*b+m[8]*c+m[12])*size-.5
+   y[j]=(m[1]*a+m[5]*b+m[9]*c+m[13])*size-.5
+   z[j]=m[2]*a+m[6]*b+m[10]*c+m[14]
+  }
+  const ax=x[1]-x[0],ay=y[1]-y[0],bx=x[2]-x[0],by=y[2]-y[0],det=ax*by-ay*bx
+  if(Math.abs(det)<1e-7)continue
+  const left=Math.max(0,Math.ceil(Math.min(...x))),right=Math.min(size-1,Math.floor(Math.max(...x)))
+  const top=Math.max(0,Math.ceil(Math.min(...y))),bottom=Math.min(size-1,Math.floor(Math.max(...y)))
+  for(let row=top;row<=bottom;row++)for(let col=left;col<=right;col++){
+   const dx=col-x[0],dy=row-y[0],u=(dx*by-dy*bx)/det,v=(ax*dy-ay*dx)/det
+   if(u<0||v<0||u+v>1)continue
+   const index=row*size+col,h=z[0]+u*(z[1]-z[0])+v*(z[2]-z[0])
+   if(h>depth[index])depth[index]=h
+  }
+ }
+}
+export function turbineShadow(turbine){
+ const fixed=new Float32Array(size*size),depth=new Float32Array(fixed.length)
+ const texture=new T.DataTexture(depth,size,size,T.RedFormat,T.FloatType)
+ const matrix=new T.Matrix4(),local=new T.Matrix4(),lastDir=new T.Vector3()
+ let angle=NaN
+ function update(direction){
+  const moved=lastDir.distanceToSquared(direction)>.000025
+  if(!moved&&angle===turbine.mesh.rotation.z)return
+  const {base,mesh,scale}=turbine
+  if(moved){
+   lastDir.copy(direction)
+   base.updateMatrixWorld()
+   const center=new T.Vector3(-.067,.5,0).applyMatrix4(base.matrixWorld)
+   const right=new T.Vector3().crossVectors(up,direction).normalize()
+   const sky=new T.Vector3().crossVectors(direction,right)
+   const k=1/(scale*span)
+   matrix.set(right.x*k,right.y*k,right.z*k,.5-right.dot(center)*k,
+    sky.x*k,sky.y*k,sky.z*k,.5-sky.dot(center)*k,
+    direction.x*k,direction.y*k,direction.z*k,.5-direction.dot(center)*k,0,0,0,1)
+   fixed.fill(0);raster(base.geometry,local.multiplyMatrices(matrix,base.matrixWorld),fixed)
+  }
+  mesh.updateMatrixWorld();angle=mesh.rotation.z
+  depth.set(fixed);raster(mesh.geometry,local.multiplyMatrices(matrix,mesh.matrixWorld),depth)
+  texture.needsUpdate=true
+ }
+ function visibility(x,y,z){
+  const m=matrix.elements
+  const s=Math.floor(size*(m[0]*x+m[4]*y+m[8]*z+m[12])),t=Math.floor(size*(m[1]*x+m[5]*y+m[9]*z+m[13]))
+  if(s<0||s>=size||t<0||t>=size)return 1
+  return depth[t*size+s]>m[2]*x+m[6]*y+m[10]*z+m[14]+.004?0:1
+ }
+ return {texture,matrix,update,visibility,size}
+}
VESPER_TURBINE

# Relative hand-pinch locomotion.
git apply <<'VESPER_GESTURES'
diff --git a/dist/main.js b/dist/main.js
index 803b288..f9724e4 100644
--- a/dist/main.js
+++ b/dist/main.js
@@ -78,7 +78,7 @@ function settings(){
  $('clockLink').onclick=clockPanel;$('audioLink').onclick=()=>audioPanel(show)
  $('home').onclick=()=>goto(0);$('flash').onclick=()=>{state.torch=!state.torch;settings()};$('instructions').onclick=help
 }
-const vrHelp='<p><b>Quest controllers</b><br>Left stick to walk, right stick to turn. Trigger to use a console or menu. A toggles the light. B opens the menu. Choose a song before entering VR, or select Choose/change song in the VR Time &amp; audio menu to return to the browser picker.</p><p><b>Hand tracking</b><br>Touch your left wrist MENU with your right index finger. Touch or trace the right wrist dial with your left index finger to set the time. Midnight is at the top and noon at the bottom. Hold a left index pinch to walk where you look. Point and pinch with your right hand to select. The menu opens when you enter VR. Touch either thumb to its middle finger to toggle it.</p>'
+const vrHelp='<p><b>Quest controllers</b><br>Left stick to walk, right stick to turn. Trigger to use a console or menu. A toggles the light. B opens the menu. Choose a song before entering VR, or select Choose/change song in the VR Time &amp; audio menu to return to the browser picker.</p><p><b>Hand tracking</b><br>Touch your left wrist MENU with your right index finger. Touch or trace the right wrist dial with your left index finger to set the time. Midnight is at the top and noon at the bottom. Pinch your left thumb and index finger, then move your hand forward, back, left or right to walk. Return to the pinch point or release to stop. Pinch and move your right hand sideways to turn using your Snap or Smooth setting. A stationary right pinch and release uses a nearby console. Point and pinch to select menu items. Pinch either thumb and middle finger to toggle your flashlight.</p>'
 function help(){show('Controls','<p><b>Desktop</b><br>WASD to walk, drag or use arrow keys to look, Shift to run, F for flashlight and M to travel. Press T for time and P for music.</p><p><b>Mobile</b><br>Move with the left joystick and swipe elsewhere to look around.</p><p>Approach a glowing diamond and tap the prompt or press E to use it.</p>'+vrHelp)}
 $('close').onclick=()=>panel.close();panel.onclick=e=>{if(e.target===panel){let b=panel.getBoundingClientRect();if(e.clientX<b.left||e.clientX>b.right||e.clientY<b.top||e.clientY>b.bottom)panel.close()}}
 $('travel').onclick=travel;$('help').onclick=help;$('adjust').onclick=settings
diff --git a/dist/vr.js b/dist/vr.js
index 5244944..949a2cb 100644
--- a/dist/vr.js
+++ b/dist/vr.js
@@ -160,11 +160,17 @@ export function setupXR(renderer,api){
   if(x<0||x>739||y<0||y>696||x%378>361||y%119>101)return [-1,h.distance]
   return [Math.floor(x/378)+2*Math.floor(y/119),h.distance]
  }
+ function resetHand(s){
+  s.anchor=null;s.tap=null;s.pinch=false;s.menu=false;s.turn=false
+ }
+ function axis(distance){
+  return Math.sign(distance)*min(1,max(0,(abs(distance)-.018)/.095))
+ }
  let manual=0
  function tick(dt,frame){
   let x=0,z=0,turn=0,head=0
   const ref=xr.getReferenceSpace(),pose=frame?.getViewerPose(ref)
-  if(!pose)return {x,z,turn,head}
+  if(!pose){inputs.forEach(resetHand);return {x,z,turn,head}}
   let rot=new Q().copy(pose.transform.orientation),pos=new V().copy(pose.transform.position)
   if(!initialized){
    initialized=true;offset.set(pos.x,0,pos.z)
@@ -180,6 +186,8 @@ export function setupXR(renderer,api){
   const hands={}
   for(const src of session.inputSources)if(src.hand&&['left','right'].includes(src.handedness))
    hands[src.handedness]=updateHand(inputs[src.handedness==='left'?0:1].hand,src,frame,ref)
+  if(!hands.left&&inputs[0].wasHand){resetHand(inputs[0]);inputs[0].wasHand=false}
+  if(!hands.right&&inputs[1].wasHand){resetHand(inputs[1]);inputs[1].wasHand=false}
   xrHead.copy(rot)
   const wristBusy=wristControls(hands,pos)
   for(let src of session.inputSources){
@@ -200,9 +208,33 @@ export function setupXR(renderer,api){
     let pinched=!!(thumb&&index&&thumb.distanceTo(index)<(s.pinch?.043:.027))
     let middle=!!(thumb&&mid&&thumb.distanceTo(mid)<(s.menu?.048:.029))
     if(pinched&&middle){if(thumb.distanceTo(index)<thumb.distanceTo(mid))middle=false;else pinched=false}
-    toggle=middle&&!s.menu
-    if(left){if(pinched&&!middle&&!visible)z=-.91}
-    else select=pinched&&!s.pinch&&!middle
+    s.wasHand=true
+    if(middle&&!s.menu&&!wristBusy)state.torch=!state.torch
+    if(visible||wristBusy||middle||!thumb||!index){
+     s.anchor=null;s.tap=null;s.turn=false
+     select=!left&&visible&&!wristBusy&&pinched&&!s.pinch&&!middle
+    }else if(pinched){
+     if(!s.pinch){
+      s.anchor=index.clone().add(thumb).multiplyScalar(.5)
+      s.heading=head;s.turn=false;s.tap=left?null:api.action()
+     }
+     if(s.anchor){
+      const dx=(index.x+thumb.x)*.5-s.anchor.x,dz=(index.z+thumb.z)*.5-s.anchor.z
+      const c=Math.cos(s.heading),sn=Math.sin(s.heading)
+      const sideways=dx*c-dz*sn,depth=dx*sn+dz*c
+      if(left){x=axis(sideways);z=axis(depth)}
+      else{
+       if(Math.hypot(dx,dz)>.025)s.tap=null
+       if(api.snap()){
+        if(abs(sideways)>.065&&!s.turn){turn=-Math.sign(sideways)*PI/6;s.turn=true}
+        if(abs(sideways)<.03)s.turn=false
+       }else turn=-axis(sideways)*dt*1.74
+      }
+     }
+    }else{
+     select=!left&&s.pinch&&s.tap&&s.tap===api.action()
+     s.anchor=null;s.tap=null;s.turn=false
+    }
     s.pinch=pinched;s.menu=middle
    }else if(src.gamepad){
     let grip=src.gripSpace&&frame.getPose(src.gripSpace,ref)
@@ -245,7 +277,7 @@ export function setupXR(renderer,api){
   turn+=manual;manual=0
   return {x,z,turn,head}
  }
- xr.addEventListener('sessionend',()=>{menuWatch.obj.visible=watch.obj.visible=menuTouched=dialActive=false;inputs.forEach(s=>s.group.visible=false);hint.obj.visible=false;close();initialized=false;firstMenu=true;api.exit();api.reset();if(pickMusic){pickMusic=false;api.chooseMusic?.()}})
+ xr.addEventListener('sessionend',()=>{menuWatch.obj.visible=watch.obj.visible=menuTouched=dialActive=false;inputs.forEach(s=>{s.group.visible=false;resetHand(s)});hint.obj.visible=false;close();initialized=false;firstMenu=true;api.exit();api.reset();if(pickMusic){pickMusic=false;api.chooseMusic?.()}})
  return {active:()=>xr.isPresenting,tick,clock(){
   let pose=xr.getCamera()
   visible=menu.obj.visible=audioPage=true
VESPER_GESTURES

# Weathered terrace paving ornament.
git apply <<'VESPER_CARVING'
diff --git a/dist/scene.js b/dist/scene.js
index 73e1d43..ada2c29 100644
--- a/dist/scene.js
+++ b/dist/scene.js
@@ -1,3 +1,4 @@
+import {terraceInlay} from './terrace-inlay.js'
 import {turbineShadow} from './turbine-shadow.js'
 import {sway} from './flowers.js'
 import {day,lighting} from './day.js'
@@ -38,12 +39,18 @@ let light=lighting(day.minutes)
 const fields=['zenith','haze','cloud','rim','beam','dir']
 for(const f of fields)uniforms[f]={value:new T.Vector3()}
 for(const f of ['warm','glowPower','night','lamps','shadowStrength','moon'])uniforms[f]={value:0}
+const pavingMask=terraceInlay()
+const carving=new T.CanvasTexture(pavingMask)
+carving.flipY=false
+carving.anisotropy=2
+uniforms.carving={value:carving}
+const carvingPixels=pavingMask.getContext('2d').getImageData(0,0,1024,1024).data
 const solid=new T.ShaderMaterial({side:T.DoubleSide,uniforms,
  vertexShader:`attribute vec3 pigment;attribute float kind;attribute vec2 warmth;varying vec3 col;varying vec3 wp;varying float type;varying vec2 st;varying vec2 lampPower;
  void main(){vec4 p=modelMatrix*vec4(position,1.);wp=p.xyz;type=kind;col=pigment/255.;st=uv;lampPower=warmth;
  gl_Position=projectionMatrix*viewMatrix*p;}`,
  fragmentShader:`varying vec3 col; varying vec3 wp; varying float type; varying vec2 st;varying vec2 lampPower;
- uniform sampler2D depthMap,rock;uniform vec2 lit;uniform vec3 tint,haze,dir,beam;uniform float night,lamp,lamps,warm,shadowStrength,glowPower;
+ uniform sampler2D depthMap,rock,carving;uniform vec2 lit;uniform vec3 tint,haze,dir,beam;uniform float night,lamp,lamps,warm,shadowStrength,glowPower;
  ${shadowGLSL}
  void main(){
  vec3 v=wp-cameraPosition;
@@ -56,6 +63,12 @@ const solid=new T.ShaderMaterial({side:T.DoubleSide,uniforms,
  c=mix(c,c*vec3(.44,.51,.4),smoothstep(.63,.99,m.g)*.72);
  float wet=smoothstep(.50,.71,m.b+m.r*.13);
  float top=abs(normalize(cross(dFdx(wp),dFdy(wp))).y);
+ if(top>.94&&abs(wp.y-4.)<.010&&abs(wp.x)<5.98&&wp.z> -1.98&&wp.z<9.98){
+  vec2 ink=texture2D(carving,(wp.xz+vec2(6.,2.))/12.).rg;
+  float wear=smoothstep(.18,.67,m.r)*(.82+.18*m.b);
+  c*=1.-ink.r*wear*.65;
+  c+=ink.g*wear*vec3(.36,.28,.16);
+ }
  float lobe=max(0.,dot(normalize(v.xz),normalize(dir.xz)));
  shine=wet*top*top*(.08+.42*pow(lobe,21.)*glowPower)*(.28+m.r);
  c*=1.-.16*wet;
@@ -396,16 +409,24 @@ function raster(A,B,C,type){
    }
    let l=1,m=0,wet=0
    if(type===0&&z>.027){let p=((((v/z)&511)<<9)+((u/z)&511))*4;wet=min(1,max(0,(noise[p+2]+noise[p]*.13-127)*.019));l=(.47+noise[p]*.00337+noise[p+2]*.00051)*(1-.16*wet);m=max(0,noise[p+1]-160)*.004;let fade=min(1,(z-.027)*15);m*=fade;l=1+(l-1)*fade;wet*=fade}
-   let dark=0,glint=0
+   let dark=0,glint=0,inlay=0
    if(type===0&&a.h!==-50){
     let y=a.h
     const worldX=u/z/(512*.395),worldZ=v/z/(512*.395)
+    if(abs(y-4)<.010&&abs(worldX)<5.98&&worldZ> -1.98&&worldZ<9.98){
+     const j=4*(Math.floor((worldZ+2)*1024/12)*1024+Math.floor((worldX+6)*1024/12))
+     const wear=min(1,max(0,(l-.5)*2))*min(1,z*8)
+     l*=1-carvingPixels[j]/255*wear*.65
+     const ivory=carvingPixels[j+1]/255*wear
+     // Adjust local pixel factors without changing the scanline interpolants.
+     inlay=ivory
+    }
     const first=sampleShadow(frameA,worldX,y,worldZ)
     dark=blendTime?first+(sampleShadow(frameB,worldX,y,worldZ)-first)*blendTime:first
     glint=wet*(1-.21*dark)*(.28+l*.57)*spec[x]
     dark*=light.shadow
    }
-   let i=j*4;px[i]=R*(l-m)*(1-dark*.14)+glint*sr;px[i+1]=G*(l-m*.74)*(1-dark*.115)+glint*sg;px[i+2]=B*(l-m*1.25)*(1-dark*.08)+glint*sb
+   let i=j*4;px[i]=R*(l-m+inlay*.72)*(1-dark*.14)+glint*sr;px[i+1]=G*(l-m*.74+inlay*.56)*(1-dark*.115)+glint*sg;px[i+2]=B*(l-m*1.25+inlay*.32)*(1-dark*.08)+glint*sb
   }
  }
 }
diff --git a/dist/terrace-inlay.js b/dist/terrace-inlay.js
new file mode 100644
index 0000000..1f77509
--- /dev/null
+++ b/dist/terrace-inlay.js
@@ -0,0 +1,39 @@
+// World-aligned carving mask. The red channel holds grooves, green holds pale tesserae.
+export function terraceInlay(){
+ const canvas=document.createElement('canvas')
+ canvas.width=canvas.height=1024
+ const g=canvas.getContext('2d'),k=canvas.width/12
+ g.fillStyle='black';g.fillRect(0,0,1024,1024)
+ g.scale(k,k);g.translate(6,2)
+ function line(points,width,color){
+  g.beginPath();points.forEach(([x,z],i)=>i?g.lineTo(x,z):g.moveTo(x,z))
+  g.lineWidth=width;g.strokeStyle=color;g.stroke()
+ }
+ function ring(radius,width,color){
+  g.beginPath();g.arc(0,0,radius,0,Math.PI*2);g.lineWidth=width;g.strokeStyle=color;g.stroke()
+ }
+ const groove='#dd0000',ivory='#00dc00'
+ for(const side of [-1,1]){
+  const x=side*1.83
+  for(const offset of [-.245,-.195,.195,.245])line([[x+offset,.14],[x+offset,9.68]],.024,groove)
+  for(let i=0;i<18;i++){
+   const z=.41+i*.52
+   const diamond=[[x,z-.22],[x+.16,z],[x,z+.22],[x-.16,z],[x,z-.22]]
+   line(diamond,.055,groove)
+   g.setLineDash([.069,.016]);line(diamond,.032,ivory);g.setLineDash([])
+  }
+ }
+ g.translate(0,3.35)
+ for(const r of [.35,.39,1.02,1.11,1.28,1.33])ring(r,.028,groove)
+ for(let i=0;i<40;i++){
+  g.save();g.rotate(i*Math.PI/20)
+  g.fillStyle=i%5===0?'#009900':ivory;g.fillRect(-.034,-1.246,.068,.093)
+  if(i%5===0){
+   const tip=i%10===0?.98:.77
+   line([[0,-.18],[-.12,-.46],[0,-tip],[.12,-.46],[0,-.18]],.032,groove)
+   g.beginPath();g.moveTo(0,-.27);g.lineTo(-.075,-.46);g.lineTo(0,-tip+.1);g.fill()
+  }
+  g.restore()
+ }
+ return canvas
+}
VESPER_CARVING

# Offshore settlement meshes.
cp package/{station,platform,factory}.glb dist/assets/
git apply <<'VESPER_RUINS'
diff --git a/dist/assets.js b/dist/assets.js
index f81e84f..6e24073 100644
--- a/dist/assets.js
+++ b/dist/assets.js
@@ -1,5 +1,5 @@
 import * as T from './three.module.min.js'
-export const assetNames=['arch','pump','turbine','lantern','bench','rubble','column','tree','stairs']
+export const assetNames=['arch','pump','turbine','lantern','bench','rubble','column','tree','stairs','factory','platform','station']
 async function decodeImage(buffer,doc,img){
  const v=doc.bufferViews[img.bufferView],blob=new Blob([buffer.slice(v.byteOffset||0,(v.byteOffset||0)+v.byteLength)],{type:img.mimeType})
  const url=URL.createObjectURL(blob),image=new Image()
diff --git a/dist/scene.js b/dist/scene.js
index ada2c29..01d6eb5 100644
--- a/dist/scene.js
+++ b/dist/scene.js
@@ -311,12 +311,16 @@ export function start(update){
    }
    m.matrixAutoUpdate=false;m.frustumCulled=false;scene.add(m);reflected.push([o,m])
   }
-  // Reuse the six tidal meshes. Clip their submerged bases in the mirror.
-  const mirrorStone=materials.column0.clone()
-  mirrorStone.uniforms=materials.column0.uniforms
-  mirrorStone.defines={TIDAL_MIRROR:1}
-  for(const o of objects)if(o.userData.asset==='column'&&o.position.y<0){
-   const m=new T.Mesh(o.geometry,mirrorStone)
+  // Reuse static geometry and clip reflections at the water surface.
+  const mirrorMaterials=new Map()
+  for(const o of objects){
+   if(o.position.y>=0||!['column','factory','platform','station'].includes(o.userData.asset))continue
+   let material=mirrorMaterials.get(o.material)
+   if(!material){
+    material=o.material.clone();material.uniforms=o.material.uniforms
+    material.defines={TIDAL_MIRROR:1};mirrorMaterials.set(o.material,material)
+   }
+   const m=new T.Mesh(o.geometry,material)
    o.updateMatrixWorld();m.matrixAutoUpdate=false;m.matrix.copy(o.matrixWorld).premultiply(mirror)
    scene.add(m)
   }
diff --git a/dist/world.js b/dist/world.js
index b2bee62..21c165c 100644
--- a/dist/world.js
+++ b/dist/world.js
@@ -329,13 +329,12 @@ for(let i=0;i<15;i++){
   for(let j=0;j<5;j++)box(x+(X-x)*j/5+1.85*s,h+.84,z-j*1.7,.12,1.22,.12,iron)
  }
 }
-for(let [x,z,h] of [[-60,-64,26],[-46,-68,16],[-76,-65,19],[-86,-57,13],[65,-24,24],[79,-9,18]]){
- for(let i=-1;i<=1;i++)for(let j of [-1,1])cyl(x+i*5,-1,z+j*5,.74,.71,9,iron,6)
- box(x,9,z,13,4,14,wall[3]);cyl(x,10,z,5.9,5.9,h-10,wall[1])
- for(let a=10;a<h;a+=3)cyl(x,a,z,6.12,6.12,.45,iron)
- cyl(x,h,z,6,.3,3,iron)
- for(let i=0;i<3;i++)cyl(x-4+i*3,h-3,z-4,.53,.38,rnd(5,14),iron,6)
-}
+// The long factory sits broadside; the open platform breaks the far skyline.
+asset('factory',-58,-.48,-64,33,-.22)
+asset('platform',-89,-.56,-83,31,.31)
+asset('station',64,-.45,-25,23,1.05)
+// Keep the existing turbine phases and background layout.
+for(let i=0;i<18;i++)r()
 for(let [x,z,h,a] of [[12,-41,20,-.46],[2,-61,16,.23],[-31,-70,14,.42],[41,-75,29,-.72],[-31,-31,16,.51],[-52,14,24,.25],[46,31,25,-1.2],[-22,83,23,3.5]]){
  rotors.push({x,y:-.45,z,a,t:r()*tau,scale:(h+.45)/.67})
 }
VESPER_RUINS
