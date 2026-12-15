// Shared lightweight maritime atmosphere and display-space filmic grade.
// Existing palette values are display-referred, not scene-linear HDR.
export const atmosphereGLSL=`
uniform float night, warm, glowPower, exposure;
uniform vec3 haze, dir, beam;
float airDensity(vec3 p){return exp(-max(0.,p.y)*.052);}
float aerialFog(vec3 camera,vec3 world){
 vec3 v=world-camera;
 // Simpson integration of the exponential height profile; analytically cheap.
 float density=(airDensity(camera)+4.*airDensity((camera+world)*.5)+airDensity(world))/6.;
 float distance=length(v);
 return 1.-exp(-max(0.,distance-1.5)*(.0058+(.0135+.0055*night)*density));
}
vec3 aerialColor(vec3 viewDir){
 float mu=max(0.,dot(viewDir,dir));
 float circumsolar=pow(mu,12.)*warm;
 float broad=pow(mu,3.)*glowPower*(1.-night);
 return haze+vec3(.31,.103,-.028)*circumsolar+beam*.043*broad;
}
vec3 filmic(vec3 color){
 vec3 c=max(color,vec3(0.))*exposure;
 float l=dot(c,vec3(.2126,.7152,.0722));
 c*=mix(.92,1.,smoothstep(.015,.28,l));
 float peak=max(max(c.r,c.g),c.b);
 // Soft toe/shoulder, hue-preserving roll-off above display white.
 float shoulder=.79+.21*(1.-exp(-max(0.,peak-.79)/.21));
 c*=min(1.,shoulder/max(peak,1.e-5));
 float grey=dot(c,vec3(.2126,.7152,.0722));
 return mix(c,vec3(grey),.035+.065*smoothstep(.78,1.,peak));
}
`
export const giGLSL=`
uniform highp sampler3D giProbes;
vec4 indirectProbe(vec3 world,vec3 normal){
 vec3 q=(world+normal*.28-vec3(-11.,0.,-13.))/vec3(22.,11.5,48.);
 float edge=min(min(min(q.x,q.y),q.z),min(min(1.-q.x,1.-q.y),1.-q.z));
 if(edge<0.)return vec4(0.,0.,0.,1.);
 vec3 size=vec3(45.,24.,97.);
 vec4 g=texture(giProbes,(q*(size-1.)+.5)/size);
 return mix(vec4(0.,0.,0.,1.),g,smoothstep(0.,.025,edge));
}
vec3 indirectFactor(vec3 world,vec3 normal){
 vec4 g=indirectProbe(world,normal);
 // Static occlusion + diffuse color transferred from surrounding geometry.
 // At night limit sun/sky bounce, but retain shaded contact definition.
 float sky=mix(.48,1.10,g.a);
 vec3 bounce=g.rgb*mix(.82,.23,night);
 return vec3(sky)+bounce;
}
`
const clamp=x=>Math.max(0,Math.min(1,x));
const smooth=(a,b,x)=>{let t=clamp((x-a)/(b-a));return t*t*(3-2*t)};
export function exposureFor(l){return 1.025+.14*l.night+.035*l.warm}
export function gradeRGB(r,g,b,exposure){
 let c=[Math.max(0,r)*exposure,Math.max(0,g)*exposure,Math.max(0,b)*exposure];
 const lum=.2126*c[0]+.7152*c[1]+.0722*c[2],toe=.92+.08*smooth(.015,.28,lum);
 c=c.map(x=>x*toe);const p=Math.max(...c),ratio=Math.min(1,(.79+.21*(1-Math.exp(-Math.max(0,p-.79)/.21)))/Math.max(p,1e-5));
 c=c.map(x=>x*ratio);const grey=.2126*c[0]+.7152*c[1]+.0722*c[2],s=.035+.065*smooth(.78,1,p);
 return c.map(x=>x+(grey-x)*s);
}
export function fogAmount(distance,cameraY,worldY,night){
 const density=y=>Math.exp(-Math.max(0,y)*.052);
 const d=(density(cameraY)+4*density((cameraY+worldY)*.5)+density(worldY))/6;
 return 1-Math.exp(-Math.max(0,distance-1.5)*(.0058+(.0135+.0055*night)*d));
}
export function probeFactor(data,x,y,z,nx,ny,nz,night){
 const p=[(x+nx*.28+11)*2,(y+ny*.28)*2,(z+nz*.28+13)*2],bounds=[44,23,96];
 const edge=Math.min(...p.map((v,i)=>Math.min(v/bounds[i],1-v/bounds[i])));
 if(edge<0)return [1,1,1];
 const base=p.map(Math.floor),f=p.map((v,i)=>v-base[i]);let g=[0,0,0,0];
 for(let dz=0;dz<2;dz++)for(let dy=0;dy<2;dy++)for(let dx=0;dx<2;dx++){
  const ix=Math.min(44,base[0]+dx),iy=Math.min(23,base[1]+dy),iz=Math.min(96,base[2]+dz);
  const offset=4*(ix+45*(iy+24*iz)),w=(dx?f[0]:1-f[0])*(dy?f[1]:1-f[1])*(dz?f[2]:1-f[2]);
  for(let c=0;c<4;c++)g[c]+=w*data[offset+c]/255;
 }
 const fade=smooth(0,.025,edge),sky=.48+.62*g[3],bounce=.82-.59*night;
 return g.slice(0,3).map(v=>1+(sky+v*bounce-1)*fade);
}
