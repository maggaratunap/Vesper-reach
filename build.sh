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
