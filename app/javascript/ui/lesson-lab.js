export function mountLessonLab(root) {
const lifetime = new AbortController();
const { signal } = lifetime;
const stage=root.querySelector('#lp-lab-stage');
if (!stage) return { destroy() { lifetime.abort(); } };
let resizeObserver;

const fallback=root.querySelector('#lp-lab-fallback');
const size=root.querySelector('#lp-lab-size');
const play=root.querySelector('#lp-lab-play');
// The icon is a span too, so name the label explicitly.
const playLabel=play.querySelector('[data-lab-play-label]');
let mode='linear',sceneState,loading=false,frame=0;
const motion=matchMedia('(prefers-reduced-motion:reduce)');
function count(){return mode==='linear'?Number(size.value):Number(size.value)**2}
function updateLesson(){
 const n=Number(size.value),total=count();
 root.querySelector('#lp-lab-size-value').textContent=`n = ${n}`;
 root.querySelector('#lp-lab-count').textContent=total;
 root.querySelector('#lp-lab-explanation').innerHTML=`items → ${total} operations.<br>${mode==='linear'?'Double the input, double the work.':'Double the input, four times the work.'}`;
 root.querySelector('#lp-lab-formula').textContent=mode==='linear'?'O(n)':'O(n²)';
 root.querySelector('#lp-lab-code').textContent=mode==='linear'?'for item in items:\n    visit(item)':'for a in items:\n    for b in items:\n        visit(a, b)';
 root.querySelector('#lp-lab-progress').textContent=`${total} operations to explore`;
 cancelAnimationFrame(frame);playLabel.textContent='Walk through';
 sceneState?.build();
}
size.addEventListener('input',updateLesson,{signal});
root.querySelectorAll('[data-lab-mode]').forEach(button=>button.addEventListener('click',()=>{
 mode=button.dataset.labMode;root.querySelectorAll('[data-lab-mode]').forEach(b=>b.setAttribute('aria-pressed',String(b===button)));updateLesson();
},{signal}));
async function initialize(){
 if(sceneState||loading)return;loading=true;
 try{
 const THREE=await import("three");
 if(signal.aborted)return;
 const renderer=new THREE.WebGLRenderer({antialias:true,alpha:true});
 renderer.setPixelRatio(Math.min(devicePixelRatio,2));renderer.setClearColor(0x000000,0);
 stage.prepend(renderer.domElement);renderer.domElement.setAttribute('aria-label','3D cubes showing the number of operations');renderer.domElement.setAttribute('role','img');
 const scene=new THREE.Scene(),camera=new THREE.OrthographicCamera(-8,8,6,-6,.1,100);
 camera.position.set(12,14,17);camera.lookAt(0,0,0);
 scene.add(new THREE.HemisphereLight(0xffffff,0xb1baa0,2.5));
 const light=new THREE.DirectionalLight(0xffffff,3);light.position.set(-6,12,8);scene.add(light);
 const group=new THREE.Group();scene.add(group);
 const geometry=new THREE.BoxGeometry(.64,.64,.64);
 const cubes=new THREE.InstancedMesh(geometry,new THREE.MeshStandardMaterial({color:0xffffff,roughness:.35,metalness:.08}),144);group.add(cubes);
 const platform=new THREE.Mesh(new THREE.BoxGeometry(11,.18,11),new THREE.MeshStandardMaterial({color:0xf1f3e9,roughness:.8}));platform.position.y=-.48;group.add(platform);
 const dummy=new THREE.Object3D(),lime=new THREE.Color(0xc9f431),dark=new THREE.Color(0x32372a),pale=new THREE.Color(0xcbd0bf);
 function render(){renderer.render(scene,camera)}
 function resize(){const w=stage.clientWidth,h=stage.clientHeight;if(!w||!h)return;renderer.setSize(w,h,false);const ratio=w/h,half=Math.max(6.8,8.4/ratio);camera.left=-half*ratio;camera.right=half*ratio;camera.top=half;camera.bottom=-half;camera.updateProjectionMatrix();render()}
 function highlight(completed=0){for(let i=0;i<count();i++)cubes.setColorAt(i,i<completed?lime:(completed?pale:dark));cubes.instanceColor.needsUpdate=true;render()}
 function build(){const n=Number(size.value);cubes.count=count();for(let i=0;i<cubes.count;i++){
 const x=mode==='linear'?i:i%n,z=mode==='linear'?0:Math.floor(i/n);
 dummy.position.set((x-(n-1)/2)*.8,0,mode==='linear'?0:(z-(n-1)/2)*.8);dummy.updateMatrix();cubes.setMatrixAt(i,dummy.matrix);
 }cubes.instanceMatrix.needsUpdate=true;cubes.computeBoundingSphere();highlight();resize()}
 sceneState={build,highlight,dispose(){geometry.dispose();cubes.material.dispose();platform.geometry.dispose();platform.material.dispose();renderer.dispose();renderer.domElement.remove()}};resizeObserver=new ResizeObserver(resize);resizeObserver.observe(stage);build();fallback.hidden=true;
 let dragging=false,lastX=0;
 renderer.domElement.addEventListener('pointerdown',e=>{if(e.pointerType==='touch')return;dragging=true;lastX=e.clientX;renderer.domElement.setPointerCapture(e.pointerId)},{signal});
 renderer.domElement.addEventListener('pointermove',e=>{if(!dragging)return;group.rotation.y+=(e.clientX-lastX)*.008;lastX=e.clientX;render()},{signal});
 renderer.domElement.addEventListener('pointerup',()=>dragging=false,{signal});renderer.domElement.addEventListener('pointercancel',()=>dragging=false,{signal});
 play.addEventListener('click',()=>{
 cancelAnimationFrame(frame);const total=count();const started=performance.now();
 function walk(now){if(root.hidden){playLabel.textContent='Walk through';return}
 const done=motion.matches?total:Math.min(total,Math.floor((now-started)/Math.min(65,3500/total)));
 highlight(done);root.querySelector('#lp-lab-progress').textContent=`${done} / ${total} operations visited`;
 playLabel.textContent=done===total?'Replay':'Walking through…';
 if(done<total)frame=requestAnimationFrame(walk);
 }frame=requestAnimationFrame(walk);
 },{signal});
 }catch(error){fallback.textContent='Each cube represents one operation. Use the controls to compare how the work grows.';stage.querySelector('.lp-lab-hint').hidden=true;play.disabled=true;console.warn('3D lesson unavailable:',error.message)}
}
const observer=new IntersectionObserver(entries=>{if(entries.some(e=>e.isIntersecting)){initialize();observer.disconnect()}},{rootMargin:'200px'});observer.observe(stage);

return { destroy() { lifetime.abort();cancelAnimationFrame(frame);observer.disconnect();resizeObserver?.disconnect();sceneState?.dispose(); } };
}
