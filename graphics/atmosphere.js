// Shared lightweight maritime atmosphere and display-space filmic grade.
// Existing palette values are display-referred, not scene-linear HDR.
export const atmosphereGLSL=`
uniform float night, warm, glowPower, exposure, cinematic;
uniform vec3 haze, dir, beam;
float airDensity(vec3 p){return exp(-max(0.,p.y)*.052);}
float aerialFog(vec3 camera,vec3 world){
 vec3 v=world-camera;
 // Simpson integration of the exponential height profile; analytically cheap.
 float density=(airDensity(camera)+4.*airDensity((camera+world)*.5)+airDensity(world))/6.;
 float distance=length(v);
 if(cinematic<.5)return 1.-exp(-max(0.,distance-1.5)*(.0058+(.0135+.0055*night)*density));
 // Clear air at terrace elevation, concentrated mist over the ocean surface.
 float seaLayer=(exp(-max(0.,camera.y)*.24)+4.*exp(-max(0.,(camera.y+world.y)*.5)*.24)+exp(-max(0.,world.y)*.24))/6.;
 return 1.-exp(-max(0.,distance-4.)*(.0045+.017*seaLayer+.0025*night));
}
vec3 aerialColor(vec3 viewDir){
 float mu=max(0.,dot(viewDir,dir));
 float circumsolar=pow(mu,12.)*warm;
 float broad=pow(mu,3.)*glowPower*(1.-night);
 if(cinematic<.5)return haze+vec3(.31,.103,-.028)*circumsolar+beam*.043*broad;
 return haze+vec3(.24,.115,.016)*circumsolar+beam*.035*broad;
}
vec3 filmic(vec3 color){
 vec3 c=max(color,vec3(0.))*exposure;
 float l=dot(c,vec3(.2126,.7152,.0722));
 if(cinematic>.5){
  // More visible filmic contrast; keep the illuminated amber edges and cool fill.
  float toe=mix(.81,1.10,smoothstep(.035,.42,l));
  c*=toe;
  float grey=dot(c,vec3(.2126,.7152,.0722));
  c=max(vec3(0.),mix(vec3(grey),c,1.17));
  float peak=max(max(c.r,c.g),c.b);
  float shoulder=.76+.24*(1.-exp(-max(0.,peak-.76)/.24));
  c*=min(1.,shoulder/max(peak,1.e-5));
  return mix(c,vec3(dot(c,vec3(.2126,.7152,.0722))),.055*smoothstep(.85,1.5,peak));
 }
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
 if(cinematic>.5){
  sky=mix(.31,1.08,smoothstep(.10,.90,g.a));
  bounce=g.rgb*mix(1.24,.52,night)*mix(vec3(1.13,.96,.83),vec3(.71,.86,1.18),night);
 }
 return vec3(sky)+bounce;
}
`
const clamp=x=>Math.max(0,Math.min(1,x));
const smooth=(a,b,x)=>{let t=clamp((x-a)/(b-a));return t*t*(3-2*t)};
const mix=(a,b,t)=>a.map((v,i)=>v+(b[i]-v)*t);
// Deliberately a visibly different color palette while retaining source sun position.
export function enhanceLighting(l){
 const target=(day,golden,dark)=>mix(mix(day,golden,l.warm),dark,l.night);
 return {...l,
  zenith:target([.11,.32,.60],[.15,.22,.39],[.016,.043,.10]),
  haze:target([.61,.77,.88],[.82,.60,.47],[.20,.31,.45]),
  cloud:target([.28,.38,.50],[.19,.18,.28],[.035,.075,.14]),
  rim:target([.97,.97,.94],[1.,.73,.46],[.28,.40,.60]),
  tint:mix(l.tint,target([.94,.96,1.],[.86,.76,.68],[.24,.32,.44]),.65),
  beam:target([1.,.94,.79],[1.,.64,.35],[.58,.76,1.])
 };
}
export function exposureFor(l,enhanced=false){return enhanced?1.04+.17*l.night+.13*l.warm:1.025+.14*l.night+.035*l.warm}
export function gradeRGB(r,g,b,exposure,enhanced=false){
 let c=[Math.max(0,r)*exposure,Math.max(0,g)*exposure,Math.max(0,b)*exposure];
 const lum=.2126*c[0]+.7152*c[1]+.0722*c[2];
 if(enhanced){
  c=c.map(x=>x*(.81+.29*smooth(.035,.42,lum)));
  const grey=.2126*c[0]+.7152*c[1]+.0722*c[2];c=c.map(x=>Math.max(0,grey+(x-grey)*1.17));
  const p=Math.max(...c),ratio=Math.min(1,(.76+.24*(1-Math.exp(-Math.max(0,p-.76)/.24)))/Math.max(p,1e-5));
  c=c.map(x=>x*ratio);const g=.2126*c[0]+.7152*c[1]+.0722*c[2],s=.055*smooth(.85,1.5,p);
  return c.map(x=>x+(g-x)*s);
 }
 const toe=.92+.08*smooth(.015,.28,lum);
 c=c.map(x=>x*toe);const p=Math.max(...c),ratio=Math.min(1,(.79+.21*(1-Math.exp(-Math.max(0,p-.79)/.21)))/Math.max(p,1e-5));
 c=c.map(x=>x*ratio);const grey=.2126*c[0]+.7152*c[1]+.0722*c[2],s=.035+.065*smooth(.78,1,p);
 return c.map(x=>x+(grey-x)*s);
}
export function fogAmount(distance,cameraY,worldY,night,enhanced=false){
 const density=y=>Math.exp(-Math.max(0,y)*(enhanced?.24:.052));
 const d=(density(cameraY)+4*density((cameraY+worldY)*.5)+density(worldY))/6;
 return enhanced?1-Math.exp(-Math.max(0,distance-4)*(.0045+.017*d+.0025*night)):1-Math.exp(-Math.max(0,distance-1.5)*(.0058+(.0135+.0055*night)*d));
}
export function probeFactor(data,x,y,z,nx,ny,nz,night,enhanced=false){
 const p=[(x+nx*.28+11)*2,(y+ny*.28)*2,(z+nz*.28+13)*2],bounds=[44,23,96];
 const edge=Math.min(...p.map((v,i)=>Math.min(v/bounds[i],1-v/bounds[i])));
 if(edge<0)return [1,1,1];
 const base=p.map(Math.floor),f=p.map((v,i)=>v-base[i]);let g=[0,0,0,0];
 for(let dz=0;dz<2;dz++)for(let dy=0;dy<2;dy++)for(let dx=0;dx<2;dx++){
  const ix=Math.min(44,base[0]+dx),iy=Math.min(23,base[1]+dy),iz=Math.min(96,base[2]+dz);
  const offset=4*(ix+45*(iy+24*iz)),w=(dx?f[0]:1-f[0])*(dy?f[1]:1-f[1])*(dz?f[2]:1-f[2]);
  for(let c=0;c<4;c++)g[c]+=w*data[offset+c]/255;
 }
 const fade=smooth(0,.025,edge),sky=enhanced?.31+.77*smooth(.10,.90,g[3]):.48+.62*g[3],bounce=enhanced?1.24-.72*night:.82-.59*night;
 if(enhanced)return g.slice(0,3).map((v,i)=>1+(sky+v*bounce*mix([1.13,.96,.83],[.71,.86,1.18],night)[i]-1)*fade);
 return g.slice(0,3).map(v=>1+(sky+v*bounce-1)*fade);
}
