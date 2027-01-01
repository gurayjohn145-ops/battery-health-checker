/* ============================================================================================
   glass.js - Premium Liquid Glass interface for PWR DIAG. Loaded only while it is selected.

   One GPU canvas lies under the text and draws every piece of glass, the liquid and the charging ring.
   How it stays light:
     - The view behind the glass never changes, so its blur is computed once and kept. No live backdrop blur.
     - The cards scroll natively above the canvas: scrolling alone costs no glass work.
     - The liquid is a small height field (one cell per 3 px). It runs while you touch and about two seconds after.
     - At rest nothing is drawn: no timer, no animation frame, no endless CSS animation.
   Everything it shows comes from the page's own data hooks; it never reads the phone itself.
   ============================================================================================ */
window.Glass = (() => {
  "use strict";
  const root = document.documentElement;
  const clamp = (v, a, b) => v < a ? a : v > b ? b : v, lerp = (a, b, t) => a + (b - a) * t, ease = t => { t = clamp(t, 0, 1); return t * t * (3 - 2 * t); };
  const el = (tag, cls, html) => { const e = document.createElement(tag); if (cls) e.className = cls; if (html != null) e.innerHTML = html; return e; };

  /* ---------------------------------------------------------------- settings ---- */
  const PARAMS = [
    { k: "blur",  n: "Blur intensity",       lo: 0, hi: 40,  d: 7,  u: " px", t: "How soft the view behind the glass is" },
    { k: "blurO", n: "Blur opacity",         lo: 0, hi: 100, d: 70, u: "%",   t: "How much of that softness shows" },
    { k: "film",  n: "Liquid glass opacity", lo: 0, hi: 100, d: 18, u: "%",   t: "Tint of the glass surface" },
    { k: "trans", n: "Glass transparency",   lo: 0, hi: 80,  d: 0,  u: "%",   t: "Lets the untouched view through every element" },
    { k: "refl",  n: "Glass reflection",     lo: 0, hi: 100, d: 80, u: "%",   t: "Bright rims, glints and light on the waves" },
    { k: "fx",    n: "Glass effect intensity", lo: 0, hi: 100, d: 80, u: "%", t: "Thickness, bending of light, strength of the liquid" }
  ];
  const DEFAULTS = PARAMS.map(p => p.d), OLD = "14,80,44,8,65,70";      // the v5.3 defaults: replaced, a changed setting is kept
  let P = {};
  const packed = () => PARAMS.map(p => P[p.k]).join(",");
  function unpack(s) {                                 // anything missing or out of range falls back to a valid value
    const a = String(s || "") === OLD ? [] : String(s || "").split(",");
    PARAMS.forEach((p, i) => { const v = a[i] === undefined || a[i].trim() === "" ? NaN : Number(a[i]); P[p.k] = Number.isFinite(v) ? Math.round(clamp(v, p.lo, p.hi)) : p.d; });
  }
  const SCENES = [["meadow", "Meadow"], ["stones", "Stones"], ["dusk", "Dusk"], ["night", "Night"]];
  const sceneOf = v => SCENES.some(s => s[0] === v) ? v : "meadow";

  /* ---------------------------------------------------------------- icons -------- */
  /* one family, drawn like the microphone of the reference: even 1.7 stroke, round ends, open shapes, red only as a level */
  const RED = "var(--lg-lvl)";
  const I = {
    search: '<circle cx="10.8" cy="10.8" r="6.1"/><path d="m15.400 15.400 4.300 4.300"/>',
    overview: '<path d="M4.800 11.300a2.600 2.600 0 0 1 .9-2l4.600-4a2.600 2.600 0 0 1 3.400 0l4.600 4a2.600 2.600 0 0 1 .9 2v5.500a2.800 2.800 0 0 1-2.800 2.800H7.600a2.800 2.800 0 0 1-2.800-2.800z"/><path d="M9.800 19.400v-3.300a2.200 2.200 0 0 1 4.400 0v3.300"/>',
    drain: '<rect x="3" y="7.300" width="15.600" height="9.400" rx="3.300"/><path d="M21.200 10.700v2.600"/><rect x="5.700" y="10" width="5.600" height="4" rx="1.300" fill="currentColor" stroke="none"/>',
    apps: '<rect x="4.300" y="4.300" width="6.300" height="6.300" rx="2.100"/><rect x="13.400" y="4.300" width="6.300" height="6.300" rx="2.100"/><rect x="4.300" y="13.400" width="6.300" height="6.300" rx="2.100"/><rect x="13.400" y="13.400" width="6.300" height="6.300" rx="2.100"/>',
    sessions: '<path d="M11 4.700a2.200 2.200 0 0 1 2 0l5.900 3a.9.9 0 0 1 0 1.600l-5.900 3a2.200 2.200 0 0 1-2 0l-5.900-3a.9.9 0 0 1 0-1.600z"/><path d="m4.700 12.400 6.300 3.200a2.200 2.200 0 0 0 2 0l6.300-3.200"/><path d="m4.700 16.200 6.300 3.200a2.200 2.200 0 0 0 2 0l6.300-3.200"/>',
    bolt: '<path d="M13.300 3.900 6.200 12.700a.8.8 0 0 0 .6 1.300h4.300l-.9 5.700a.4.4 0 0 0 .7.300l7-8.700a.8.8 0 0 0-.6-1.300h-4.200l.9-5.800a.4.4 0 0 0-.7-.3z"/>',
    wave: '<path d="M9.600 4.500a7.900 7.900 0 1 0 4.800 0"/><path d="M12.700 7.700 9.500 12.200h2.500v0h2.500l-3.200 4.500"/>',
    settings: '<path d="M3.900 8h7.900M17.600 8h2.500M3.900 16h2.500M12.200 16h7.900"/><circle cx="14.700" cy="8" r="2.600"/><circle cx="9.300" cy="16" r="2.600"/>',
    glass: '<path d="M12 4c3.600 4 5.900 6.900 5.900 10a5.900 5.900 0 0 1-11.800 0c0-3.100 2.300-6 5.900-10z"/><path d="M9.200 14.400a2.900 2.900 0 0 0 2.300 2.700"/>',
    scan: '<path d="M4 8.600V7a3 3 0 0 1 3-3h1.600M15.400 4H17a3 3 0 0 1 3 3v1.600M20 15.400V17a3 3 0 0 1-3 3h-1.600M8.600 20H7a3 3 0 0 1-3-3v-1.600"/><path d="M8 12h8"/>',
    sync: '<path d="M19 10.200A7.300 7.300 0 0 0 5.800 8.400M5 13.800a7.300 7.300 0 0 0 13.200 1.800"/><path d="M5.400 4.800v3.800h3.800M18.600 19.200v-3.800h-3.800"/>',
    reset: '<path d="M4.900 7.300h14.200M9.400 7.100V6a1.800 1.800 0 0 1 1.800-1.800h1.600A1.800 1.800 0 0 1 14.600 6v1.100M6.700 7.500l.7 9.700a2.600 2.600 0 0 0 2.600 2.500h4a2.600 2.600 0 0 0 2.600-2.500l.7-9.700"/>',
    scene: '<rect x="3.700" y="5" width="16.600" height="14" rx="3.700"/><circle cx="8.900" cy="9.900" r="1.500"/><path d="m4.400 16.900 3.700-3.500a1.600 1.600 0 0 1 2.200 0l2.200 2.100 2.300-2.500a1.600 1.600 0 0 1 2.300-.1l3 2.900"/>',
    flow: '<path d="M3.400 12c1.800-6 4.200-6 5.800 0s4 6 5.700 0 4-6 5.700 0"/>',
    temp: '<path d="M14.500 13.300V6.700a2.500 2.500 0 0 0-5 0v6.600a4.300 4.300 0 1 0 5 0z"/><path d="M12 10v6.600" stroke="' + RED + '"/>',
    cell: '<rect x="7.200" y="5.500" width="9.600" height="14.900" rx="3.400"/><path d="M10.700 3.100h2.600"/><rect x="9.700" y="11.300" width="4.600" height="6.600" rx="1.500" fill="currentColor" stroke="none"/>',
    chev: '<path d="m9.900 7.400 4.600 4.600-4.600 4.600"/>',
    stop: '<rect x="6.400" y="6.400" width="11.200" height="11.200" rx="3.200" fill="currentColor" stroke="none"/>'
  };
  I.logs = I.bolt;
  const ico = (n, s) => `<svg viewBox="0 0 24 24" width="${s || 20}" height="${s || 20}" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${I[n]}</svg>`;

  /* ---------------------------------------------------------------- navigation -- */
  const NAV = [
    { id: "search",   n: "Search" },
    { id: "overview", n: "Overview",         tab: "all",      sec: "sec-hero" },
    { id: "drain",    n: "Drain",            tab: "drain",    sec: "sec-mon" },
    { id: "apps",     n: "Apps",             tab: "drain",    sec: "sec-drain-apps" },
    { id: "sessions", n: "Sessions",         tab: "drain",    sec: "sec-drain-list" },
    { id: "logs",     n: "Charge logs",      tab: "logs",     sec: "sec-logs" },
    { id: "wave",     n: "Charge animation", tab: "all",      sec: "sec-chganim" },
    { id: "settings", n: "Settings",         tab: "settings", sec: "sec-settings" },
    { id: "glass",    n: "Glass effects",    tab: "settings", sec: "sec-glass" }
  ];
  const navBy = id => NAV.find(n => n.id === id);

  /* ---------------------------------------------------------------- springs ------ */
  class Spring {
    constructor(v, k = 260, c = 25) { this.x = this.t = v; this.v = 0; this.k = k; this.c = c; }
    snap(v) { this.x = this.t = v; this.v = 0; return this; }
    step(dt) {
      if (this.v === 0 && this.x === this.t) return false;
      for (let left = dt; left > 0; left -= 0.008) {             // small fixed sub-steps: same motion at any frame rate
        const h = Math.min(0.008, left); this.v += (-this.k * (this.x - this.t) - this.c * this.v) * h; this.x += this.v * h;
      }
      if (Math.abs(this.x - this.t) < 0.03 && Math.abs(this.v) < 0.6) { this.x = this.t; this.v = 0; }
      return true;
    }
  }
  const group = (o, k, c) => { const g = {}; for (const n in o) g[n] = new Spring(o[n], k, c); return g; };
  const aim = (g, o) => { for (const n in o) g[n].t = o[n]; };
  const snapTo = (g, o) => { for (const n in o) g[n].snap(o[n]); };
  const stepAll = (g, dt) => { let m = false; for (const n in g) if (g[n].step(dt)) m = true; return m; };

  /* ---------------------------------------------------------------- shaders ------ */
  const VS = "attribute vec2 a;uniform vec4 uRect;uniform vec2 uView;varying vec2 p;void main(){p=uRect.xy+a*uRect.zw;gl_Position=vec4(p.x/uView.x*2.-1.,1.-p.y/uView.y*2.,0.,1.);}";
  const VSB = "attribute vec2 a;varying vec2 p;void main(){p=a;gl_Position=vec4(a*2.-1.,0.,1.);}";
  const FSB = "precision mediump float;varying vec2 p;uniform sampler2D t;uniform vec2 d;void main(){vec3 c=texture2D(t,p).rgb*.1532;float w;" +
    "w=.1448;c+=(texture2D(t,p+d).rgb+texture2D(t,p-d).rgb)*w;w=.1217;c+=(texture2D(t,p+d*2.).rgb+texture2D(t,p-d*2.).rgb)*w;w=.0911;c+=(texture2D(t,p+d*3.).rgb+texture2D(t,p-d*3.).rgb)*w;" +
    "w=.0438;c+=(texture2D(t,p+d*4.).rgb+texture2D(t,p-d*4.).rgb)*w;w=.022;c+=(texture2D(t,p+d*5.).rgb+texture2D(t,p-d*5.).rgb)*w;gl_FragColor=vec4(c,1.);}";

  /* The liquid. A height field that obeys the wave equation with surface tension: tension makes fine ripples run ahead of the
     thick main ring. A finger pushes the surface down; letting go releases it. r height, g speed, ba slope (what the glass needs). */
  const FSW = `precision highp float;varying vec2 p;uniform sampler2D t;uniform vec2 d;uniform vec4 uK;uniform vec4 uF[3];uniform vec4 uG[3];
float h(float x,float y){return texture2D(t,p+vec2(x,y)*d).r;}
float seg(vec2 q,vec2 a,vec2 b){vec2 v=q-a,w=b-a;return length(v-w*clamp(dot(v,w)/max(dot(w,w),1e-4),0.,1.));}
void main(){vec4 s=texture2D(t,p);float c=s.r,l=h(-1.,0.),r=h(1.,0.),u=h(0.,-1.),b=h(0.,1.),n=l+r+u+b;
  float dg=h(-1.,-1.)+h(1.,-1.)+h(-1.,1.)+h(1.,1.),f=h(-2.,0.)+h(2.,0.)+h(0.,-2.)+h(0.,2.);
  float v=s.g+uK.x*(n-4.*c)-uK.y*(20.*c-8.*n+2.*dg+f);
  vec2 q=p/d,e=min(q,1./d-q);v*=uK.z*mix(.83,1.,smoothstep(0.,7.,min(e.x,e.y)));
  for(int i=0;i<3;i++){if(uG[i].x<.1)continue;float k=seg(q,uF[i].xy,uF[i].zw)/uG[i].x,g=exp(-k*k);v+=g*uG[i].y*(-uG[i].z-c)+g*(1.-k*k)*uG[i].w;}
  gl_FragColor=vec4(c+v,v,(r-l)*.5,(b-u)*.5);}`;

  const COMMON = `precision highp float;
varying vec2 p;
uniform sampler2D tS,tB,tS2,tB2;
uniform vec4 uUv;                 // css px -> picture
uniform float uMix,uDpr,uAlpha;
const vec3 W=vec3(.2126,.7152,.0722);
vec3 S(vec2 q){vec2 u=q*uUv.xy+uUv.zw;vec3 c=texture2D(tS,u).rgb;if(uMix>.001)c=mix(c,texture2D(tS2,u).rgb,uMix);return c;}
float hash(vec2 q){return fract(sin(dot(q,vec2(12.9898,78.233)))*43758.5453);}
`;
  const LIB = COMMON + `uniform sampler2D tH;
uniform vec4 uA;                  // blur opacity, keep (1 - transparency), reflection, effect
uniform vec3 uSmoke;              // colour of the glass tint
uniform vec4 uW;                  // liquid: 1/width, 1/height, strength (0 = calm), slope scale
uniform vec2 uGr;                 // its grid
uniform vec4 uTo;                 // finger: x, y, light, colour
vec3 B(vec2 q){vec2 u=q*uUv.xy+uUv.zw;vec3 c=texture2D(tB,u).rgb;if(uMix>.001)c=mix(c,texture2D(tB2,u).rgb,uMix);return c;}
float box(vec2 q,vec2 h,float r){vec2 d=abs(q)-h+r;return length(max(d,0.))+min(max(d.x,d.y),0.)-r;}
vec4 H(vec2 u){                   // smooth (cubic) read of the height field, so highlights are clean curves
  vec2 s=u*uGr-.5,f=fract(s);s=floor(s);vec2 g=1.-f,w0=g*g*g/6.,w3=f*f*f/6.,w1=2./3.-f*f*(2.-f)*.5,w2=1.-w0-w1-w3;
  vec2 a=w0+w1,b=w2+w3,x=(s-.5+w1/a)/uGr,y=(s+1.5+w3/b)/uGr;
  return (texture2D(tH,x)*a.x+texture2D(tH,vec2(y.x,x.y))*b.x)*a.y+(texture2D(tH,vec2(x.x,y.y))*a.x+texture2D(tH,y)*b.x)*b.y;}
/* one piece of thick clear glass.  d: distance to the edge (negative inside)  n: outward normal  bw: width of the curved edge
   film: tint  lift: 0 plate, 1 raised lens  sh: shadow  mid, hf: centre and half size */
vec4 glass(vec2 q,float d,vec2 n,float bw,float film,float lift,float sh,vec2 mid,vec2 hf){
  vec3 w=vec3(0.);
  if(uW.z>.002&&d<8.){vec4 h=H(q*uW.xy);float m=length(h.ba)*uW.w;w=vec3(h.ba*uW.w/(1.+m*.95),h.r)*uW.z;d-=clamp(w.z*1.5,-2.2,2.6);}   // the outline swells with the wave
  float cov=clamp(.5-d*uDpr,0.,1.),e=-d;
  float shade=d>0.?sh*exp(-d*d/(lift>.5?70.:230.)):sh;shade=max(shade,.46*exp(-(d-.45)*(d-.45)*2.6));
  if(cov<=0.)return vec4(0.,0.,0.,shade*(1.-smoothstep(28.,38.,d)))*uAlpha;
  float fx=uA.w,t=clamp(1.+d/bw,0.,1.),t2=t*t;
  float bend=t/sqrt(max(1.-t2,.055));                              // a round edge bends light more the steeper it gets
  vec2 o=-n*bend*mix(1.5,12.5,fx);
  if(lift>.5)o+=(mid-q)*.20*fx;                                    // a lens magnifies
  o-=w.xy*(10.+17.*fx);
  float far=dot(o,o),ca=.075*fx;vec3 c;
  if(far>.6)c=vec3(S(q+o*(1.+ca)).r,S(q+o).g,S(q+o*(1.-ca)).b);else c=S(q+o);      // colour fringes where the bend is strong
  c=mix(c,B(q+o),max(uA.x*(1.-.85*smoothstep(.25,.95,t)),.58*smoothstep(.45,.85,t))*(1.-.55*lift));   // the steep edge is read softly, or fine texture would smear into streaks
  c=mix(c,uSmoke,film*(1.-.45*t2));
  if(lift>.5){float y=clamp((q.y-mid.y)/max(hf.y,1.),-1.,1.);c*=.86+.10*y;c+=(.5+.5*y)*.085*uA.z;}  // dark at the top, silver at the bottom
  // the body darkens by itself only where the picture behind is bright, so white text always reads; the edge stays clear
  float keep=uA.y,T=.365+.03*lift,ls=dot(S(q),W);keep=max(keep,1.-T*.72/max(ls,.001));
  float l=dot(c,W),cap=max((T-ls*(1.-keep))/keep,.03),kn=cap*.62;
  if(l>kn){float m=cap-(cap-kn)*exp((kn-l)/(cap-kn));float dk=1.-mix(m/l,1.,smoothstep(.45,1.,t)*.9);c*=1.-dk;
    c=mix(c,dot(c,W)*uSmoke/dot(uSmoke,W),dk*.62)*(1.-.19*dk);}                 // darkened glass takes the colour of the scene instead of going grey
  // light on the edge: a dark hairline, then a bright one, strongest top left and bottom right
  float di=dot(n,vec2(-.42,-.91)),up=max(di,0.),dn=max(-di,0.),hi=uA.z*(1.+.25*lift);
  float rim=exp(-(e-1.15)*(e-1.15)*2.7)*(.24+.70*up*up+.98*pow(dn,1.6));
  float glow=pow(dn,2.2)*exp(-e*e/(bw*bw*.10))*.20+up*up*exp(-e*e/(bw*bw*.03))*.06;
  c*=1.-.30*pow(up,1.4)*exp(-(e-5.)*(e-5.)/16.)*fx;                // the shaded band just under the upper edge
  c+=(rim*1.08+glow)*hi*mix(vec3(1.),B(q)*1.4+.3,.16);
  if(lift>.5){vec2 g=(q-mid)-vec2(.36,-.52)*hf;c+=exp(-dot(g,g)/5.5)*.85*hi*step(12.,hf.x)*step(hf.x,36.);}      // the small glint
  if(uW.z>.002){                                                   // light running over the waves: thin bright lines, dark backs
    float r=dot(w.xy,vec2(-.42,-.91))*1.45,ln=(r-.34)/.075,lt=pow(clamp(r,0.,1.),1.5)*.42+exp(-ln*ln)*.40+smoothstep(.02,.16,r)*.07;
    vec3 tn=mix(vec3(1.,.84,.79),vec3(.80,.88,1.),clamp(.5+w.x*1.2,0.,1.));
    c=c*(1.-clamp(-r*.85,0.,.50))+lt*tn*(.30+.72*uA.z);
  }
  if(uTo.z+uTo.w>.004){                                            // the finger lights the glass from inside
    vec2 g=q-uTo.xy;float k=dot(g,g);c+=exp(-k/2600.)*uTo.z*.17;
    float x=clamp(g.x/85.,-1.,1.);vec3 s=x<0.?mix(vec3(.95,.32,.72),vec3(1.,.50,.16),-x):x<.45?mix(vec3(.95,.32,.72),vec3(.52,.32,1.),x/.45):mix(vec3(.52,.32,1.),vec3(.12,.72,.95),(x-.45)/.55);
    c+=s*exp(-g.x*g.x/7800.-(g.y-10.)*(g.y-10.)/2100.)*uTo.w*.34;
  }
  c+=(hash(q*uDpr)-.5)/170.;                                       // hides banding in soft skies
  keep=max(keep,max(clamp(rim*hi*1.2,0.,1.),lift*.6));
  return vec4(clamp(c,0.,1.)*keep*cov,keep*cov+shade*(1.-cov))*uAlpha;
}
`;
  const FS1 = LIB + `uniform vec4 uR;uniform vec4 uQ;       // centre, half size | radius, film, lift, shadow
void main(){vec2 v=p-uR.xy;float r=min(uQ.x,min(uR.z,uR.w)),d=box(v,uR.zw,r);
  if(d>38.){gl_FragColor=vec4(0.);return;}
  float bw=min(mix(7.,24.,uA.w),min(uR.z,uR.w)*.92);vec2 n=vec2(0.);
  if(d>-bw-3.){vec2 w=abs(v)-uR.zw+r;n=max(w.x,w.y)>0.?normalize(max(w,vec2(0.))+1e-4):(w.x>w.y?vec2(1.,0.):vec2(0.,1.));n*=vec2(v.x<0.?-1.:1.,v.y<0.?-1.:1.);}
  gl_FragColor=glass(p,d,n,bw,uQ.y,uQ.z,uQ.w,uR.xy,uR.zw);}`;
  const N = 6;
  const FSG = LIB + `uniform vec4 uR[${N}];uniform vec4 uQ[${N}];uniform vec3 uBul;uniform vec4 uF;   // R: left, centre y, half width, half height | Q: radius, melt, taper, on | F: film rail, film side, border x, shadow
float map(vec2 q){float d=1e3;for(int i=0;i<${N};i++){if(uQ[i].w<.5)continue;vec4 R=uR[i];vec2 h=R.zw;float sx=0.;
    if(i==0){float t=clamp((q.y-R.y+R.w)/(2.*R.w),0.,1.);h.x+=uQ[0].z*smoothstep(.12,1.,t);float g=(q.y-uBul.x)/uBul.z;sx=uBul.y*exp(-g*g);}
    float e=box(q-vec2(R.x+h.x,R.y),h+vec2(sx,0.),min(uQ[i].x,min(h.x,h.y)));float k=uQ[i].y;
    if(k>.5){float s=max(k-abs(d-e),0.)/k;d=min(d,e)-s*s*k*.25;}else d=min(d,e);}
  return d;}
void main(){float d=map(p);if(d>38.){gl_FragColor=vec4(0.);return;}
  float bw=mix(6.,17.,uA.w);vec2 n=vec2(0.);
  if(d>-bw-3.&&d<8.){n=vec2(map(p+vec2(.7,0.))-d,map(p+vec2(0.,.7))-d);n=normalize(n+1e-5);}
  gl_FragColor=glass(p,d,n,bw,mix(uF.x,uF.y,smoothstep(uF.z,uF.z+12.,p.x)),0.,uF.w,p,vec2(0.));}`;

  /* The charging ring. Every number comes from measuring the phone's own lock-screen animation: one turn of light in 4 s,
     a wave every 2 s that leaves at right angles to the light, runs from 1.2 to 1.9 radii and splits the picture into colours. */
  const FSR = COMMON + `uniform vec4 uC;       // centre, radius, ring opacity
uniform vec4 uV;       // angle of the light, power, glitter, opacity of the dimmed picture
uniform vec4 uP;       // age of wave 1, age of wave 2, rising light 0..1, its strength
uniform vec2 uZ;       // time, height
vec4 wave(float a,float l,float sd){if(a<=0.||a>=1.2)return vec4(0.);float w=uC.z*.082*(1.+.8*a),x=(l-uC.z*(1.19+.70*a))/w,ev=smoothstep(0.,.10,a)*exp(-a*2.3)*smoothstep(1.2,.85,a);
  float g=x*exp(-x*x*.85)*2.,ag=.12+.88*pow(sd,1.5);vec3 y=vec3(x+.62)+vec3(.05,0.,-.05);   // the caustic is a contour line around the swell: a closed lens of light that shrinks to a streak
  vec3 k=(exp(-y*y*1.25)*pow(sd,3.2)*ev*1.62-.42)/.052;
  vec3 rb=vec3(exp(-(x-2.25)*(x-2.25)*3.),exp(-(x-1.85)*(x-1.85)*3.)*.86,exp(-(x-1.40)*(x-1.40)*3.)+exp(-(x-3.1)*(x-3.1)*2.2)*.42)*.21*ag*ev;
  return vec4(rb+exp(-k*k)*(.55+.75*pow(sd,4.)),g*uC.z*.46*ag*ev);}
void main(){vec2 q=p-uC.xy;float l=length(q)+1e-3,R=uC.z;vec2 u=q/l,br=vec2(cos(uV.x),sin(uV.x));float al=dot(u,br),sd=1.-al*al,pw=uV.y;
  vec4 a=wave(uP.x,l,sd),b=wave(uP.y,l,sd);float o=a.w+b.w;
  vec3 bg=abs(o)>.4?vec3(S(p-u*o).r,S(p-u*o*1.13).g,S(p-u*o*1.27).b):S(p);bg*=.27;
  vec3 ad=(a.rgb+b.rgb)*uC.w;
  // the ring: red sits a hair inside, blue a hair outside, so its edges break into colour once it is powered
  float lb=.36+.74*smoothstep(-.62,.80,al),hw=R*.0265;vec3 rr=abs(vec3(l)-R-vec3(-1.,0.,1.)*R*.0072*pw);
  vec3 core=smoothstep(vec3(hw+.7),vec3(hw-.7),rr),halo=exp(-rr/(R*.045))*.55+exp(-rr/(R*.15))*.24;
  vec3 tl=mix(vec3(1.),vec3(.80,1.,.84),pw*smoothstep(.15,.9,dot(u,vec2(-br.y,br.x))));
  ad+=(core*tl*lb*mix(.74,1.12,pw)+halo*pw*lb*lb*vec3(.92,.96,1.12))*uC.w;
  // glitter drifting outward inside the ring
  if(uV.z>.01&&l<R*.965&&l>R*.44){float rn=l/R,an=atan(q.y,q.x);vec2 g=vec2(an*11.459,rn*15.-uZ.x*.34),id=floor(g),f=fract(g);id.x=mod(id.x,72.);
    float h1=hash(id),h2=hash(id+7.3),h3=hash(id+19.7);
    if(h1>.60){vec2 k=(f-vec2(.25+.5*h2,.25+.5*h3))*vec2(l*.0873,R/15.);float tw=pow(.5+.5*sin(uZ.x*(1.6+2.6*h2)+h3*40.),3.),sz=.55+1.5*h3*h3;
      vec3 y=vec3(k.y-.9*sz,k.y,k.y+.9*sz);ad+=exp(-(k.x*k.x*1.5+y*y*.8)/(sz*sz))*tw*uV.z*smoothstep(.44,.66,rn)*smoothstep(.965,.90,rn)*uC.w;}}
  // the light that rises from the charging port first
  if(uP.w>.01){float y0=uZ.y*(1.06-1.30*uP.z),y=p.y-y0;float hz=smoothstep(-26.,46.,y)*exp(-max(y,0.)/(uZ.y*.36));vec2 c=floor(p/2.2);float s=step(.968,hash(c+floor(uZ.x*9.)*.37))*smoothstep(-10.,20.,y)*exp(-max(y,0.)/90.);
    ad+=(hz*.34*vec3(.92,.95,1.)+s*.55)*uP.w;}
  float A=uV.w;ad+=(hash(p*uDpr)-.5)/190.*A;
  gl_FragColor=vec4(bg*A+max(ad,0.),min(1.,A+(1.-A)*clamp(max(ad.r,max(ad.g,ad.b)),0.,1.)));}`;

  /* ---------------------------------------------------------------- renderer ----- */
  class Renderer {
    constructor(cv) {
      this.cv = cv; this.scale = 1; this.tex = {}; this.lost = false;
      const gl = this.gl = cv.getContext("webgl", { alpha: true, premultipliedAlpha: true, antialias: false, depth: false, stencil: false, preserveDrawingBuffer: false, powerPreference: "default" });
      if (!gl) throw new Error("WebGL is not available");
      const hp = gl.getShaderPrecisionFormat(gl.FRAGMENT_SHADER, gl.HIGH_FLOAT);
      if (!hp || !hp.precision) throw new Error("this GPU is too old for the glass shader");
      this.par = gl.getExtension("KHR_parallel_shader_compile");
      const base = ["uRect", "uView", "tS", "tB", "tS2", "tB2", "uUv", "uMix", "uDpr", "uAlpha"], lib = base.concat(["tH", "uA", "uSmoke", "uW", "uGr", "uTo"]);
      // all programs are sent to the driver at once, their results are read later: the page keeps moving meanwhile
      this.one = this.prog(VS, FS1, lib.concat(["uR", "uQ"])); this.goo = this.prog(VS, FSG, lib.concat(["uR", "uQ", "uBul", "uF"])); this.blr = this.prog(VSB, FSB, ["t", "d"]);
      this.ring = this.prog(VS, FSR, base.concat(["uC", "uV", "uP", "uZ"])); this.wat = this.prog(VSB, FSW, ["t", "d", "uK", "uF", "uG"]);
      this.buf = gl.createBuffer(); gl.bindBuffer(gl.ARRAY_BUFFER, this.buf);
      gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([0, 0, 1, 0, 0, 1, 1, 1]), gl.STATIC_DRAW); gl.enableVertexAttribArray(0); gl.vertexAttribPointer(0, 2, gl.FLOAT, false, 0, 0);
      gl.enable(gl.BLEND); gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA); gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, false);
      this.flat = this.texture(1, 1);                       // what the glass reads while the liquid is calm
    }
    prog(vs, fs, names) {
      const gl = this.gl, mk = (t, s) => { const o = gl.createShader(t); gl.shaderSource(o, s); gl.compileShader(o); return o; };
      const pr = gl.createProgram(), a = mk(gl.VERTEX_SHADER, vs), b = mk(gl.FRAGMENT_SHADER, fs); gl.attachShader(pr, a); gl.attachShader(pr, b); gl.bindAttribLocation(pr, 0, "a"); gl.linkProgram(pr);
      return { pr, a, b, names };
    }
    async ready() {                                         // wait without blocking, then check every program
      const gl = this.gl, all = [this.one, this.goo, this.blr, this.ring, this.wat], t0 = performance.now();
      if (this.par) while (!all.every(u => gl.getProgramParameter(u.pr, this.par.COMPLETION_STATUS_KHR)) && performance.now() - t0 < 4000) await new Promise(r => setTimeout(r, 12));
      for (const u of all) {
        if (!gl.getProgramParameter(u.pr, gl.LINK_STATUS) && !gl.isContextLost()) throw new Error("shader: " + (gl.getShaderInfoLog(u.b) || gl.getShaderInfoLog(u.a) || gl.getProgramInfoLog(u.pr)));
        gl.deleteShader(u.a); gl.deleteShader(u.b); u.names.forEach(n => { u[n] = gl.getUniformLocation(u.pr, n); });
      }
      return this;
    }
    texture(w, h, data, type, nearest) {
      const gl = this.gl, t = gl.createTexture(), f = nearest ? gl.NEAREST : gl.LINEAR; gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D, t);
      if (data) gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGB, gl.RGB, gl.UNSIGNED_BYTE, data); else gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, w, h, 0, gl.RGBA, type || gl.UNSIGNED_BYTE, null);
      for (const [k, v] of [[gl.TEXTURE_MIN_FILTER, f], [gl.TEXTURE_MAG_FILTER, f], [gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE]]) gl.texParameteri(gl.TEXTURE_2D, k, v);
      return t;
    }
    target(w, h, type) { const gl = this.gl, t = this.texture(w, h, null, type), f = gl.createFramebuffer(); gl.bindFramebuffer(gl.FRAMEBUFFER, f); gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, t, 0); return { t, f }; }
    drop(o) { if (o) { this.gl.deleteTexture(o.t); this.gl.deleteFramebuffer(o.f); } }
    /* picture -> sharp texture + two small ones for the cached blur */
    addScene(name, pic) {
      const gl = this.gl, w = Math.round(pic.width / 4), h = Math.round(pic.height / 4);
      const s = { w, h, iw: pic.width, sharp: this.texture(0, 0, pic), px: -1, a: this.target(w, h), b: this.target(w, h) }; gl.bindFramebuffer(gl.FRAMEBUFFER, null); this.tex[name] = s;
    }
    dropScene(name) { const s = this.tex[name]; if (!s) return; this.gl.deleteTexture(s.sharp); this.drop(s.a); this.drop(s.b); delete this.tex[name]; }
    blur(name, cssPx, pxPerCss) {                         // separable gaussian, only when the radius really changed
      const s = this.tex[name], gl = this.gl; if (!s) return; const key = Math.round(cssPx * 100);
      if (s.px === key) return; s.px = key;
      const sig = Math.max(0.6, cssPx * pxPerCss * (s.w / s.iw)), rounds = sig > 5 ? 3 : 2, st = sig / Math.sqrt(rounds) / 2.35;
      gl.disable(gl.BLEND); gl.useProgram(this.blr.pr); gl.viewport(0, 0, s.w, s.h); gl.activeTexture(gl.TEXTURE0); gl.uniform1i(this.blr.t, 0);
      const go = (src, dst, x, y) => { gl.bindFramebuffer(gl.FRAMEBUFFER, dst); gl.bindTexture(gl.TEXTURE_2D, src); gl.uniform2f(this.blr.d, x, y); gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4); };
      go(s.sharp, s.b.f, st / s.w, 0); go(s.b.t, s.a.f, 0, st / s.h);
      for (let i = 1; i < rounds; i++) { go(s.a.t, s.b.f, st / s.w, 0); go(s.b.t, s.a.f, 0, st / s.h); }
      gl.bindFramebuffer(gl.FRAMEBUFFER, null); gl.enable(gl.BLEND);
    }
    /* ---- liquid ---- */
    pool(W, H) {                                            // one cell every 3 css px, half-float so slow waves stay smooth
      const gl = this.gl, w = Math.round(W / 3), h = Math.round(H / 3); if (this.sea && this.sea.w === w && this.sea.h === h) return;
      if (this.sea) { this.drop(this.sea.a); this.drop(this.sea.b); this.sea = null; }
      const hf = gl.getExtension("OES_texture_half_float"), hl = gl.getExtension("OES_texture_half_float_linear"); gl.getExtension("EXT_color_buffer_half_float"); let type = hf && hl ? hf.HALF_FLOAT_OES : 0;
      const make = () => { const a = this.target(w, h, type), good = gl.checkFramebufferStatus(gl.FRAMEBUFFER) === gl.FRAMEBUFFER_COMPLETE, b = this.target(w, h, type); gl.bindFramebuffer(gl.FRAMEBUFFER, null); if (good) return { w, h, a, b }; this.drop(a); this.drop(b); return null; };
      this.sea = type ? make() : null;
      if (!this.sea && gl.getExtension("OES_texture_float") && gl.getExtension("OES_texture_float_linear")) { gl.getExtension("WEBGL_color_buffer_float"); type = gl.FLOAT; this.sea = make(); }
      while (gl.getError()) ; this.still();
    }
    still() { const gl = this.gl, s = this.sea; if (!s) return; [s.a, s.b].forEach(x => { gl.bindFramebuffer(gl.FRAMEBUFFER, x.f); gl.clearColor(0, 0, 0, 0); gl.clear(gl.COLOR_BUFFER_BIT); }); gl.bindFramebuffer(gl.FRAMEBUFFER, null); }
    flow(steps, F, Q, damp) {
      const gl = this.gl, s = this.sea, u = this.wat; if (!s) return; gl.disable(gl.BLEND); gl.useProgram(u.pr); gl.viewport(0, 0, s.w, s.h); gl.activeTexture(gl.TEXTURE0); gl.uniform1i(u.t, 0);
      gl.uniform2f(u.d, 1 / s.w, 1 / s.h); gl.uniform4f(u.uK, 0.118, 0.0387, damp, 0); gl.uniform4fv(u.uF, F); gl.uniform4fv(u.uG, Q);
      for (let i = 0; i < steps; i++) {
        if (i === 1) { for (let k = 0; k < 3; k++) { F[4 * k] = F[4 * k + 2]; F[4 * k + 1] = F[4 * k + 3]; Q[4 * k + 3] = 0; } gl.uniform4fv(u.uF, F); gl.uniform4fv(u.uG, Q); }     // a kick counts once
        gl.bindFramebuffer(gl.FRAMEBUFFER, s.b.f); gl.bindTexture(gl.TEXTURE_2D, s.a.t); gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4); const x = s.a; s.a = s.b; s.b = x;
      }
      gl.bindFramebuffer(gl.FRAMEBUFFER, null); gl.enable(gl.BLEND);
    }
    size(w, h, dpr) {
      this.w = w; this.h = h; this.dpr = dpr * this.scale; const W = Math.round(w * this.dpr), H = Math.round(h * this.dpr);
      if (this.cv.width !== W || this.cv.height !== H) { this.cv.width = W; this.cv.height = H; }
    }
    begin(w, h) { const gl = this.gl; this.vw = w || this.w; this.vh = h || this.h; const pw = Math.round(this.vw * this.dpr), ph = Math.round(this.vh * this.dpr); gl.viewport(0, this.cv.height - ph, pw, ph); gl.clearColor(0, 0, 0, 0); gl.clear(gl.COLOR_BUFFER_BIT); }
    use(u, o) {
      const gl = this.gl, A = this.tex[o.scene], Z = o.mix > 0.001 && this.tex[o.next] ? this.tex[o.next] : A, T = [[A.sharp, u.tS], [A.a.t, u.tB], [Z.sharp, u.tS2], [Z.a.t, u.tB2]]; gl.useProgram(u.pr);
      if (u.tH !== undefined) T.push([o.sea && this.sea ? this.sea.a.t : this.flat, u.tH]);
      T.forEach((t, i) => { if (!t[1]) return; gl.activeTexture(gl.TEXTURE0 + i); gl.bindTexture(gl.TEXTURE_2D, t[0]); gl.uniform1i(t[1], i); });
      gl.uniform2f(u.uView, this.vw, this.vh); gl.uniform4fv(u.uUv, o.uv); gl.uniform1f(u.uMix, Z === A ? 0 : o.mix); gl.uniform1f(u.uDpr, this.dpr); gl.uniform1f(u.uAlpha, o.alpha == null ? 1 : o.alpha);
      if (u.uA) { gl.uniform4fv(u.uA, o.A); gl.uniform3fv(u.uSmoke, o.smoke); const s = this.sea; gl.uniform4f(u.uW, 1 / this.w, 1 / this.h, o.sea && s ? o.sea : 0, 7.2); gl.uniform2f(u.uGr, s ? s.w : 1, s ? s.h : 1); gl.uniform4fv(u.uTo, o.touch || [0, 0, 0, 0]); }
    }
    quad(u, x, y, w, h) { const gl = this.gl; gl.uniform4f(u.uRect, x, y, w, h); gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4); }
    plate(o, r) {                                         // one rounded plate, pill or lens
      const u = this.one, gl = this.gl, m = r.lift ? 24 : 38; this.use(u, o); gl.uniform4f(u.uR, r.x + r.w / 2, r.y + r.h / 2, r.w / 2, r.h / 2); gl.uniform4f(u.uQ, r.r, r.film, r.lift || 0, r.sh);
      this.quad(u, r.x - m, r.y - m, r.w + 2 * m, r.h + 2 * m);
    }
    liquid(o, g) {                                        // up to N shapes that melt into each other
      const u = this.goo, gl = this.gl; this.use(u, o); gl.uniform4fv(u.uR, g.R); gl.uniform4fv(u.uQ, g.Q); gl.uniform3fv(u.uBul, g.bulge); gl.uniform4fv(u.uF, g.F);
      this.quad(u, g.x0, g.y0, g.x1 - g.x0, g.y1 - g.y0);
    }
    halo(o, c) { const u = this.ring, gl = this.gl; this.use(u, o); gl.uniform4fv(u.uC, c.C); gl.uniform4fv(u.uV, c.V); gl.uniform4fv(u.uP, c.P); gl.uniform2f(u.uZ, c.t, this.vh); this.quad(u, 0, 0, this.vw, this.vh); }
    free() { const e = this.gl && this.gl.getExtension("WEBGL_lose_context"); if (e) e.loseContext(); this.gl = null; this.tex = {}; this.sea = null; this.cv.width = this.cv.height = 1; }
  }

  /* ---------------------------------------------------------------- state -------- */
  let on = false, ac = null, R = null, noGL = false, dom = {}, G = {}, statics = [], voiceCache = new Map();
  let open = false, active = "overview", dirty = true, prevDirty = true, scene = "stones", from = "stones", settled = true, need = {}, guardOn = false;
  const reduce = () => window.matchMedia && matchMedia("(prefers-reduced-motion: reduce)").matches;

  const rail = group({ left: 8, cy: 0, hx: 22, hy: 22, tap: 0, r: 22 }, 230, 22);   // tap = extra half width at the bottom (the panel pours down)
  rail.tap.k = 130; rail.tap.c = 17;
  const side = group({ left: 30, cy: 0, hx: 8, hy: 8, r: 16 }, 320, 24);             // label or quick-look card
  const logo = group({ left: 8, cy: 0, hx: 22, hy: 22 }, 230, 22), foot = group({ left: 8, cy: 0, hx: 22, hy: 22 }, 230, 22);
  const chev = group({ left: 60, cy: 0, hx: 14, hy: 14 }, 260, 20), moon = group({ left: 8, cy: 0, hx: 22, hy: 22 }, 260, 20);
  const lens = group({ L: 0, R: 0, T: 0, B: 0, r: 18, a: 0 }, 330, 27), pane = group({ a: 1, x: 0 }, 210, 26);
  const bul = group({ y: 0, a: 0 }, 420, 26), blend = new Spring(1, 60, 16), light = group({ x: 0, y: 0, z: 0, w: 0 }, 420, 40);
  light.z.k = light.w.k = 150; light.z.c = light.w.c = 21;
  let sideOn = false, sideWant = "", holed = false;

  /* ---------------------------------------------------------------- wording ------ */
  /* The original interface speaks in capitals. Here the same strings become plain sentences. */
  const KEEP = new Set("BMS FCC OEM SOH UID SOC IR AC USB GPU OK PWR DIAG BLP OPLUS ETA".split(" "));
  const FIX = { WH: "Wh", MAH: "mAh", MA: "mA", WEBUI: "WebUI", ANDROID: "Android", "ANDROID'S": "Android's", GLYPH: "Glyph", HZ: "Hz", OPLUS: "OPlus" };
  "JAN FEB MAR APR MAY JUN JUL AUG SEP OCT NOV DEC MON TUE WED THU FRI SAT SUN".split(" ").forEach(m => { FIX[m] = m[0] + m.slice(1).toLowerCase(); });
  const PHRASE = { "REAL BATTERY HEALTH": "Battery health", "WATT-HOUR (WH) CAPACITY TANK": "Energy tank", "CHARGE SESSION LOGS (ALL)": "Charge logs", "LIVE CHARGING INTEGRATOR": "Charging now", "GLYPH: SOC %": "Shows level", "GLYPH: HEALTH %": "Shows health",
    "GLYPH: POWER W": "Shows power", "GLYPH: TEMP \u00B0C": "Shows temperature", "FLOW": "Current", "THERMAL": "Temperature", "MEASURING...": "Measuring...", "SYNC NOW": "Sync now", "Capacity Lost (Wear)": "Capacity lost", "Est. Internal Resistance": "Internal resistance", "RESET WH LOGS": "Reset logs", "Coulomb Energy Pumped": "Charge added", "Session Time / ETA": "Session time", "Peak Power / Temp": "Peak power", "LEVEL :": "Level:", "DRAIN HISTORY CLEARED": "Drain history cleared" };
  function voice(s) {
    const w0 = PHRASE[s.trim()]; if (w0) return s.replace(s.trim(), w0);
    if (!/[A-Z]{2}|\d\s?[HMS]\b|\/\s?H\b|->| :|(^|[ (])-\d/.test(s)) return s;
    let r = voiceCache.get(s); if (r !== undefined) return r;
    r = s.replace(/[A-Z][A-Z']+/g, (w, i) => {
      if (/[a-z]/.test(s[i - 1] || "") || /[a-z]/.test(s[i + w.length] || "")) return w;      // part of a mixed-case word such as dBm
      return FIX[w] || (KEEP.has(w) ? w : w.toLowerCase());
    }).replace(/(\d\s?)([HMS])\b/g, (m, a, b) => a + b.toLowerCase()).replace(/(^|%) ?\/\s?H\b/g, "$1/h").replace(/\/H\b/g, "/h")
      .replace(/([a-z] )A(?= [a-z])/g, "$1a").replace(/ :/g, ":").replace(/%->/g, "\u2192").replace(/%\u2192/g, "\u2192").replace(/(^|[ (])-(?=\d)/g, "$1\u2212");
    r = r.replace(/^([^A-Za-z0-9]*)([a-z])/, (m, a, b) => a.includes("%") || /^(m[AW]|dB)/.test(r.slice(a.length)) ? m : a + b.toUpperCase());
    if (voiceCache.size > 400) voiceCache.clear();
    voiceCache.set(s, r); return r;
  }
  function translateStatic() {
    statics = [];
    [document.querySelector(".app"), $("run")].forEach(box => {
      const w = document.createTreeWalker(box, NodeFilter.SHOW_TEXT); let n;
      while ((n = w.nextNode())) { const v = voice(n.data); if (v !== n.data) { statics.push([n, n.data, v]); n.data = v; } }
    });
  }

  /* ---------------------------------------------------------------- DOM ---------- */
  function build() {
    const lg = el("div", "", `
      <div class="lg-scene"><img alt="" decoding="async"><img alt="" decoding="async"></div>
      <canvas class="lg-gl"></canvas>
      <header class="lg-title"><strong></strong><span></span></header>`);
    lg.id = "lg";
    const nav = el("div", "", `
      <div class="lg-scrim"></div>
      <div class="lg-mark">${ico("bolt", 21)}</div>
      <div class="lg-brand"><strong>PWR DIAG</strong><span>Battery health <i class="ver"></i></span></div>
      <button class="lg-round lg-chev" aria-label="Open the menu" aria-expanded="false">${ico("chev", 16)}</button>
      <div class="lg-rail" role="navigation" aria-label="Sections">${NAV.map(n => `<button class="lg-ri" data-nav="${n.id}" aria-label="${n.n}">${ico(n.id, 21)}<i class="lg-dot"></i></button>`).join("")}<i class="lg-sep"></i></div>
      <button class="lg-round lg-moon" aria-label="Next background">${ico("scene", 20)}</button>
      <button class="lg-soc" aria-label="Battery status"><b>--</b></button>
      <div class="lg-status"><strong>--</strong><span>--</span></div>
      <div class="lg-tip" aria-hidden="true"></div>
      <div class="lg-peek" role="dialog" aria-label="Quick look"></div>
      <div class="lg-panel" aria-hidden="true" inert>
        <label class="lg-search">${ico("search", 18)}<input type="search" placeholder="Search" autocomplete="off" spellcheck="false" aria-label="Search sections and settings"></label>
        <div class="lg-home">
          <div class="lg-tiles">${["overview", "drain", "apps", "sessions"].map(id => `<button class="lg-tile" data-nav="${id}">${ico(id, 20)}<em data-live="${id}"></em><span>${navBy(id).n}</span></button>`).join("")}</div>
          <h2>Tools</h2>
          ${["logs", "wave", "settings", "glass"].map(id => `<button class="lg-row" data-nav="${id}">${ico(id, 19)}<span>${navBy(id).n}</span><em data-live="${id}"></em></button>`).join("")}
          <button class="lg-row" data-act="scan">${ico("scan", 19)}<span>Run a scan</span><em></em></button>
          <h2 class="lg-h-latest">Latest sessions</h2><div class="lg-latest"></div>
        </div>
        <div class="lg-found" hidden></div>
      </div>`);
    nav.id = "lg-nav";
    const cg = el("div", "", `<canvas></canvas><div class="cg-in"><p class="cg-cap"></p><div class="cg-num"><b></b><i>%</i></div><div class="cg-badge">${ico("bolt", 30)}<div><span></span><strong></strong></div></div></div><button class="cg-stop" aria-label="Close">${ico("stop", 24)}</button>`);
    cg.id = "lg-charge"; cg.setAttribute("role", "dialog"); cg.setAttribute("aria-label", "Charging");
    document.body.prepend(lg); document.body.append(nav, cg);
    const q = s => lg.querySelector(s) || nav.querySelector(s), c = s => cg.querySelector(s);
    dom = { lg, nav, cg, app: document.querySelector(".app"), title: q(".lg-title"), gl: q(".lg-gl"), scrim: q(".lg-scrim"), chev: q(".lg-chev"), rail: q(".lg-rail"), sep: q(".lg-sep"), moon: q(".lg-moon"),
      soc: q(".lg-soc"), tip: q(".lg-tip"), peek: q(".lg-peek"), panel: q(".lg-panel"), search: q(".lg-search input"), home: q(".lg-home"), found: q(".lg-found"), latest: q(".lg-latest"),
      pics: [...lg.querySelectorAll(".lg-scene img")], items: [...nav.querySelectorAll(".lg-ri")], live: {},
      cgCv: c("canvas"), cap: c(".cg-cap"), num: c(".cg-num b"), pct: c(".cg-num i"), badge: c(".cg-badge"), bName: c(".cg-badge span"), bVal: c(".cg-badge strong"), stop: c(".cg-stop") };
    nav.querySelectorAll("[data-live]").forEach(e => { dom.live[e.dataset.live] = e; });
    nav.querySelector(".ver").textContent = VERSION;
    dress(); buildSettings(); buildSegs();
  }

  /* The original's dot-matrix parts get their glass counterparts; undress() puts every one of them back. */
  let undo = [];
  function dress() {
    undo = []; [["bolt", "bolt"], ["wave", "flow"], ["temp", "temp"], ["batt", "cell"], ["sync", "sync"], ["reset", "reset"]].forEach(([id, n]) => {
      const s = $("ico-" + id); if (!s) return; const old = [s.getAttribute("viewBox"), s.innerHTML, s.getAttribute("class")]; s.setAttribute("viewBox", "0 0 24 24"); s.setAttribute("class", "lg-ico"); s.innerHTML = I[n];
      undo.push(() => { s.setAttribute("viewBox", old[0]); s.innerHTML = old[1]; s.setAttribute("class", old[2]); });
    });
    const gc = document.querySelector(".glyph-circle"), g = el("div", "lg-gauge", "<canvas></canvas><b>--</b>"); gc.append(g); dom.gauge = g.firstChild; dom.gaugeT = g.lastChild; undo.push(() => g.remove());
    const sec = $("sec-chganim"), m = el("div", "lg-mini", "<canvas></canvas><b></b><span></span>"); $("ca-cv").after(m); dom.mini = m; dom.miniCv = m.children[0]; dom.miniT = m.children[1]; dom.miniS = m.children[2]; undo.push(() => m.remove());
    const b = el("button", "btn btn-outline lg-auto"); sec.querySelector(".btn-row").append(b); dom.auto = b; undo.push(() => b.remove());
    const note = el("div", "hist-meta lg-note", "Plays full screen when you plug in while this page is open. The light and the waves follow your phone's own charging screen."); m.after(note); undo.push(() => note.remove());
    [["wh-dots", "tank"], ["chg-dots", "chg"]].forEach(([id, k]) => { const e = $(id), f = el("i", "lg-fill"); e.append(f); dom[k + "Fill"] = f; undo.push(() => f.remove()); });
  }
  function undress() { undo.reverse().forEach(f => f()); undo = []; }

  function buildSettings() {
    const s = el("section", "card hidden", `
      <div class="card-header"><span class="kicker">Glass effects</span><button class="tag-pill lg-reset">Reset to default</button></div>
      <div class="lg-stage"><canvas></canvas><b>Drag the drop</b></div>
      <div class="set-row"><div class="set-label">Background<small>Also on the picture button in the sidebar</small></div><div class="theme-switch set-ctl" id="lg-scenes" role="group" aria-label="Background">${SCENES.map(([id, n]) => `<button class="theme-btn" data-scene="${id}">${n}</button>`).join("")}</div></div>
      ${PARAMS.map(p => `<div class="lg-slide"><label for="lg-${p.k}">${p.n}<output id="lgv-${p.k}"></output></label><input type="range" id="lg-${p.k}" min="${p.lo}" max="${p.hi}" step="1"><small>${p.t}</small></div>`).join("")}
      <div class="lg-guard hidden">Where the view is bright, the glass darkens itself a little so the text stays readable.</div>
      <div class="set-row"><div class="set-label">Frame check<small id="lg-fps">Plays touches, the menu and scrolling for 5 seconds and measures every frame on this phone</small></div><button class="bm-btn lg-test">Run</button></div>`);
    s.id = "sec-glass"; $("sec-settings").after(s);
    dom.sec = s; dom.stage = s.querySelector("canvas"); dom.guard = s.querySelector(".lg-guard");
  }

  /* ---------------------------------------------------------------- layout ------- */
  function measure() {
    const cs = getComputedStyle(dom.nav), W = innerWidth, H = innerHeight, it = parseFloat(cs.paddingTop) || 0, ib = parseFloat(cs.paddingBottom) || 0;
    if (G.W === W && document.activeElement === dom.search && H < G.H) return false;        // the keyboard is up: keep the layout
    const L = 8, T = it + 8, B = H - ib - 8, PW = Math.min(320, W - 56);
    G = { W, H, L, T, B, PW, top: T + 52, railB: B - 104, panB: B - 52, px: 60, pw: Math.min(W - 68, 560), dpr: Math.min(window.devicePixelRatio || 1, 2) };
    G.ph = B - G.top; G.cr = Math.min(W * 0.381, H * 0.235); G.cx = W / 2; G.cy = H / 2;
    // a short screen (landscape, split screen) keeps the most used icons on the rail; the menu always has all of them
    const h = G.railB - G.top, pad = 8, gap = 10, most = Math.max(1, Math.floor((h - 2 * pad - gap) / 31)), first = ["search", "overview", "drain", "settings", "apps", "sessions", "logs", "glass", "wave"].slice(0, most);
    const shown = NAV.filter(v => first.includes(v.id)), n = shown.length, step = Math.min(58, (h - 2 * pad - gap) / n), y0 = G.top + pad + (h - 2 * pad - gap - step * n) / 2, tools = shown.findIndex(v => NAV.indexOf(v) >= 5);
    G.step = step; G.ys = NAV.map(v => { const i = shown.indexOf(v); return i < 0 ? -9999 : y0 + step * (i + 0.5) + (tools >= 0 && i >= tools ? gap : 0); });
    const st = root.style, set = (k, v) => st.setProperty("--lg-" + k, v + "px");
    set("top", G.top); set("t", T); set("b", H - B); set("pw", PW); set("px", G.px); set("cw", G.pw); set("cr", G.cr);
    dom.rail.style.cssText = `top:${G.top}px;height:${h}px`;
    const bh = Math.min(44, step); dom.items.forEach((b, i) => { b.style.display = G.ys[i] < 0 ? "none" : ""; b.style.height = bh + "px"; b.style.top = G.ys[i] - G.top - bh / 2 + "px"; });
    dom.sep.style.display = tools > 0 ? "" : "none"; dom.sep.style.top = pad + (y0 - G.top - pad) + step * tools + gap / 2 + "px";
    // rows shrink to fit, so the panel never needs to scroll; the session list goes first on very short screens
    const room = G.panB - G.top - 20 - 42 - 10, fit = k => (room - 2 * 26 * (k ? 1 : 0.5) - 12) / (5 + (k ? 3 * 0.8 : 0) + 2 * 1.72);
    let row = fit(true); G.latest = row >= 27; if (!G.latest) row = fit(false); dom.nav.classList.toggle("lg-low", row < 30); row = clamp(row, 30, 45);
    set("row", row.toFixed(1)); dom.nav.classList.toggle("lg-short", !G.latest);
    if (R) { R.size(W, H, G.dpr); R.pool(W, H); }
    uvFor(); dirty = prevDirty = true; return true;
  }
  function uvFor() {                                        // same maths as object-fit: cover, so glass and picture line up
    const ia = 1080 / 2340, W = G.W, H = G.H, k = Math.max(W, H * ia), kh = k / ia;
    G.uv = [1 / k, 1 / kh, 0.5 - W / 2 / k, 0.5 - H / 2 / kh]; G.pxPerCss = 720 / k;
  }

  /* what the sliders mean for the shader, with the readability floor applied */
  const SMOKE = { stones: [0.055, 0.085, 0.175], meadow: [0.030, 0.105, 0.045], dusk: [0.115, 0.115, 0.135], night: [0.050, 0.066, 0.110] };
  function look() {
    const m = clamp(blend.x, 0, 1), nd = lerp(need[from] || 0, need[scene] || 0, m); let keep = 1 - P.trans / 100, film = P.film / 100 * 0.92;
    guardOn = nd > 0 && P.trans > 25;                       // the shader darkens bright spots itself; the plain CSS glass needs one even tint
    if (noGL) { keep = Math.max(keep, nd / 0.92); film = Math.max(film, nd / keep); }
    return { A: [P.blurO / 100 * clamp(P.blur / 3, 0, 1), keep, P.refl / 100, P.fx / 100], film: Math.min(0.92, film), smoke: SMOKE[from].map((v, i) => lerp(v, SMOKE[scene][i], m)) };
  }
  function optFor(K) {
    const m = clamp(blend.x, 0, 1), o = { scene: from, next: scene, mix: m, uv: G.uv, A: K.A, smoke: K.smoke, sea: 0, touch: [0, 0, 0, 0] };
    if (!R.tex[from] || m > 0.999) { o.scene = scene; o.mix = 0; } return o;
  }

  /* ---------------------------------------------------------------- liquid ------- */
  /* Every finger on the screen pushes the surface down; lifting it lets the surface go. The rest is the wave equation. */
  const sea = { until: 0, f: new Map(), kicks: [], live: false, debt: 0 }, F3 = new Float32Array(12), Q3 = new Float32Array(12);
  const wet = () => R && !R.lost && R.sea && P.fx > 3 && !reduce();
  function touch(id, x, y, kind, soft) {                    // kind: 1 down, 0 move, -1 up
    if (!wet()) return; const now = performance.now(); let f = sea.f.get(id);
    if (kind === 1) { f = { x, y, px: x, py: y, soft: soft || 1, fresh: true }; sea.f.set(id, f); }
    else if (!f) return; else { f.x = x; f.y = y; }
    if (kind === -1) { sea.f.delete(id); sea.kicks.push({ x: f.x, y: f.y, r: 5.2, k: 0.30 * f.soft }); }
    sea.until = now + 2100; if (Engine) Engine.wake();
  }
  const splash = (x, y, k = -0.5, r = 6) => { if (!wet()) return; sea.kicks.push({ x, y, r, k }); sea.until = performance.now() + 2100; Engine.wake(); };
  function flow(now, dt) {
    if (!R.sea) return false; if (sea.f.size) sea.until = Math.max(sea.until, now + 1500);
    if (now >= sea.until) { if (sea.live) { sea.live = false; sea.kicks.length = 0; R.still(); dirty = true; } return false; }
    sea.live = true; sea.debt = clamp(sea.debt + dt * 0.12, 0, 4); const steps = Math.round(sea.debt); sea.debt -= steps; if (!steps) return true;    // 120 steps a second at any refresh rate
    F3.fill(0); Q3.fill(0); const cx = R.sea.w / G.W, cy = R.sea.h / G.H, a = 0.35 + 0.65 * P.fx / 100; let n = 0;
    for (const f of sea.f.values()) {
      if (n > 2) break; const go = Math.hypot(f.x - f.px, f.y - f.py);
      F3.set([f.px * cx, f.py * cy, f.x * cx, f.y * cy], 4 * n); Q3.set([4.32, 0.124, 1.05 * a * f.soft * (1 + Math.min(0.5, go / 40)), f.fresh ? -0.51 * a * f.soft : 0], 4 * n); f.px = f.x; f.py = f.y; f.fresh = false; n++;
    }
    while (n < 3 && sea.kicks.length) { const k = sea.kicks.shift(); F3.set([k.x * cx, k.y * cy, k.x * cx, k.y * cy], 4 * n); Q3.set([k.r * 0.8, 0, 0, k.k * 1.5 * a], 4 * n); n++; }
    R.flow(steps, F3, Q3, 0.982); return true;
  }

  /* ---------------------------------------------------------------- drawing ------ */
  const RA = new Float32Array(4 * N), QA = new Float32Array(4 * N);
  function shape(i, left, cy, hx, hy, r, melt, taper, vis) { RA[4 * i] = left; RA[4 * i + 1] = cy; RA[4 * i + 2] = hx; RA[4 * i + 3] = hy; QA[4 * i] = r; QA[4 * i + 1] = melt; QA[4 * i + 2] = taper; QA[4 * i + 3] = vis ? 1 : 0; }
  const melt = g => 26 * (0.35 + 0.65 * P.fx / 100) * clamp((Math.abs(g.left.x - g.left.t) + Math.abs(g.cy.x - g.cy.t)) / 26, 0, 1);

  const drop = { x: 0.74, y: 0.42, hold: false };          // the drop in the preview, in stage units
  function drawStage(K) {
    const c = dom.stage, w = c.clientWidth, h = c.clientHeight; if (!w || !R) return;
    const o = optFor(K), W = Math.round(w * R.dpr), H = Math.round(h * R.dpr); if (c.width !== W || c.height !== H) { c.width = W; c.height = H; }
    const k = w / 0.92, kh = k * 2340 / 1080, top = 0.30; o.uv = [1 / k, 1 / kh, 0.04, top];
    R.begin(w, h);
    const save = [RA.slice(), QA.slice()]; for (let i = 0; i < N; i++) QA[4 * i + 3] = 0;
    shape(0, w * 0.08, h * 0.5, w * 0.24, 25, 25, 0, 0, true); shape(1, drop.x * w - 27, drop.y * h, 27, 27, 27, 34 * (0.4 + 0.6 * P.fx / 100), 0, true);
    R.liquid(o, { R: RA, Q: QA, bulge: [0, 0, 30], F: [K.film, K.film, 1e4, 0.2], x0: 0, y0: 0, x1: w, y1: h });
    const g = c.getContext("2d"), img = dom.pics.find(i => i.dataset.n === scene); g.setTransform(1, 0, 0, 1, 0, 0);
    if (img && img.naturalWidth) { const iw = img.naturalWidth, ih = img.naturalHeight; g.drawImage(img, 0.04 * iw, top * ih, iw * 0.92, h / kh * ih, 0, 0, W, H); }
    g.drawImage(R.cv, 0, 0, W, H, 0, 0, W, H);
    RA.set(save[0]); QA.set(save[1]);
  }

  function draw(now) {
    if (!R.tex[scene]) return;
    const K = look(), o = optFor(K); R.blur(scene, P.blur, G.pxPerCss); if (blend.x < 0.999) R.blur(from, P.blur, G.pxPerCss);
    if (prevDirty) { prevDirty = false; if (!dom.sec.classList.contains("hidden")) { drawStage(K); dom.guard.classList.toggle("hidden", !guardOn); } }
    R.begin(); const cover = cv.on ? cv.dim : 0;
    if (cover < 0.995) {
      const s = sea.live ? clamp((sea.until - now) / 420, 0, 1) : 0; o.sea = s; o.touch = [light.x.x, light.y.x, light.z.x, light.w.x * K.A[3]];
      const op = clamp((rail.hx.x - 22) / Math.max(1, G.PW / 2 - 22), 0, 1);
      if (pane.a.x > 0.01) {                                 // title and content plate
        o.alpha = clamp(pane.a.x, 0, 1); const dx = pane.x.x;
        R.plate(o, { x: 96 + dx, y: G.T, w: G.pw - 36, h: 44, r: 22, film: K.film, sh: 0.18 });
        R.plate(o, { x: G.px + dx, y: G.top, w: G.pw, h: G.ph, r: 26, film: K.film, sh: 0.18 }); o.alpha = 1;
      }
      const q = Object.assign({}, o); q.A = o.A.slice(); q.A[1] = lerp(o.A[1], 1, clamp(op * 3, 0, 1)); if (sideOn) q.A[1] = 1;
      shape(0, rail.left.x, rail.cy.x, rail.hx.x, rail.hy.x, rail.r.x, 0, rail.tap.x, true);
      shape(1, side.left.x, side.cy.x, side.hx.x, side.hy.x, side.r.x, sideOn ? Math.max(melt(side), side.left.x < 58 ? 14 : 0) : 0, 0, sideOn);
      [logo, chev, moon, foot].forEach((g, i) => shape(2 + i, g.left.x, g.cy.x, g.hx.x, g.hy.x, 30, melt(g), 0, g.hx.x > 1));
      const right = open || op > 0.01 ? Math.max(G.PW + 60, rail.left.x + 2 * rail.hx.x + 60) : sideOn ? side.left.x + 2 * side.hx.x + 44 : 130;
      R.liquid(q, { R: RA, Q: QA, bulge: [bul.y.x, bul.a.x, 46], F: [lerp(K.film * 0.7, K.film, op), K.film, op > 0.02 ? 1e4 : 58, 0.22], x0: 0, y0: 0, x1: Math.min(G.W, right), y1: G.H });
      if (lens.a.x > 0.02) {
        const w = lens.R.x - lens.L.x, h = lens.B.x - lens.T.x;
        if (w > 4 && h > 4) { q.alpha = clamp(lens.a.x, 0, 1); R.plate(q, { x: lens.L.x, y: lens.T.x, w, h, r: lens.r.x, film: K.film * 0.5, lift: 1, sh: 0.30 }); }
      }
    }
    if (cv.on) R.halo(o, cv.u);
    hole();
  }
  /* A label or quick look slides over the cards. The cards are cut out exactly where that glass is, so nothing shows through it. */
  function hole() {
    if (!sideOn) { if (holed) { holed = false; dom.app.style.clipPath = ""; } return; }
    const x0 = side.left.x - G.px, x1 = x0 + 2 * side.hx.x, y0 = side.cy.x - side.hy.x - G.top, y1 = y0 + 2 * side.hy.x, r = Math.min(side.r.x, side.hy.x, side.hx.x), f = v => v.toFixed(1);
    holed = true; if (x1 < 2) { dom.app.style.clipPath = ""; return; }
    dom.app.style.clipPath = `path(evenodd,"M-9 -9H${G.pw + 9}V${f(G.ph + 9)}H-9ZM${f(x0 + r)} ${f(y0)}H${f(x1 - r)}Q${f(x1)} ${f(y0)} ${f(x1)} ${f(y0 + r)}V${f(y1 - r)}Q${f(x1)} ${f(y1)} ${f(x1 - r)} ${f(y1)}H${f(x0 + r)}Q${f(x0)} ${f(y1)} ${f(x0)} ${f(y1 - r)}V${f(y0 + r)}Q${f(x0)} ${f(y0)} ${f(x0 + r)} ${f(y0)}Z")`;
  }

  /* DOM parts that ride on the springs */
  const place = (e, x, y, s) => { const v = `translate(${x.toFixed(2)}px,${y.toFixed(2)}px)` + (s ? ` scale(${s.toFixed(3)})` : ""); if (e._tr !== v) { e._tr = v; e.style.transform = v; } };
  function ride() {
    place(dom.chev, chev.left.x + chev.hx.x - 22, chev.cy.x - 22, open ? 0 : chev.hx.x / 14); place(dom.moon, moon.left.x + moon.hx.x - 22, moon.cy.x - 22, moon.hx.x / 22);
    if (!open) dom.items.forEach((b, i) => {
      const d = (G.ys[i] - bul.y.x) / 34, g = bul.a.x / 7 * Math.exp(-d * d), s = 1 + 0.36 * g, dy = bul.a.x / 7 * clamp(d * 34, -40, 40) * 0.22 * Math.exp(-d * d * 0.35);
      place(b, 0, Math.abs(dy) < 0.02 ? 0 : dy, Math.abs(s - 1) < 0.002 ? 1 : s);
    });
  }

  let slow = 0, seen = 0, moveScale = 1;
  function resize(k) { R.scale = k; R.size(G.W, G.H, G.dpr); dirty = true; }
  function tick(now, dt) {
    if (!on) return false; const s = Math.min(0.05, dt / 1000); let mv = feel(s);
    if (cv.on) { chargeFrame(now); mv = true; }
    if (!R || R.lost) { [chev, moon, bul].forEach(g => { if (stepAll(g, s)) mv = true; }); ride(); return mv ? undefined : false; }   // plain CSS glass: only the DOM moves
    let gl = dirty || prevDirty || cv.on; [rail, side, logo, foot, chev, moon, lens, bul, pane, light].forEach(g => { if (stepAll(g, s)) gl = true; });
    if (blend.step(s)) { gl = true; if (blend.x === 1 && from !== scene) { R.dropScene(from); from = scene; } }
    if (sideOn && !sideWant && (side.left.x < 38 || side.left.x === side.left.t)) { sideOn = false; gl = true; }
    if (flow(now, dt)) gl = true;
    if (!gl) {
      if (!settled) { settled = true; seen = slow = 0; if (R.scale < 1) { resize(1); draw(now); dirty = false; } }
      return mv ? undefined : false;
    }
    if (settled) { settled = false; if (moveScale < 1) resize(moveScale); }
    dirty = false; draw(now); ride();
    // sustained slow frames while moving: draw fewer pixels instead of dropping frames
    if (dt < 200) { seen++; if (dt > 21) slow++; if (seen >= 30) { if (slow > 10 && moveScale > 0.5) { moveScale = moveScale > 0.8 ? 0.75 : 0.5; resize(moveScale); draw(now); dirty = false; } seen = slow = 0; } }
    return undefined;
  }
  const wake = () => { dirty = true; if (on) Engine.wake(); };

  /* ---------------------------------------------------------------- charging ring ---- */
  /* One sequence for two jobs: "charge" when you plug in (light rises from the port, then the ring) and "run" for the
     Run Process (the ring at once, the number counts the scan and ends on the health value). */
  const cv = { on: false, mode: "", t0: 0, out: 0, dim: 0, shown: "", soc: 0, at: 0, rate: 0, o: null, u: { C: [0, 0, 0, 0], V: [0, 0, 0, 0], P: [0, 0, 0, 0], t: 0 } };
  const packW = d => Math.abs(Number(d.is_dual_cell) ? Number(d.pack_power_w != null ? d.pack_power_w : d.power_w * 2) : Number(d.power_w || 0));
  const isFast = d => /VOOC|WARP/i.test(String(d.chg_tech || ""));
  /* level with decimals: the coulomb counter over the full capacity, never outside the percent the phone reports */
  function fineSoc(d) { const c = Number(d.capacity) || 0, f = Number(d.fcc_mah) || 0, r = f > 0 ? Number(d.rem_mah) / f * 100 : 0; return c >= 100 ? 100 : clamp(Number.isFinite(r) && r > 0 ? r : c, c, c + 0.99); }
  function socFrom(d, snap) {
    const v = fineSoc(d), f = Number(d.fcc_mah) || 0, dual = Number(d.is_dual_cell) ? 2 : 1, now = performance.now();
    cv.rate = d.status === "Charging" && f > 0 ? Math.min(0.12, Math.abs(Number(d.current_a) || 0) * 1000 * dual / f / 36) : 0;       // percent per second from the live current
    cv.top = Math.min(100, (Number(d.capacity) || 0) + 0.99); if (snap || v > cv.soc || cv.soc > cv.top) cv.soc = v; cv.at = now;
  }
  const put = (e, v) => { if (e.textContent !== v) e.textContent = v; };
  function play(mode, o = {}) {
    if (!on || cv.on) return false; const d = latestData || {}; if (open) toggle(false); hideSide();
    Object.assign(cv, { on: true, mode, t0: performance.now(), out: 0, dim: 0, shown: "", stage: -1, end: 0, o }); if (latestData) socFrom(d, true);
    dom.cg.className = "on m-" + mode; dom.cg.classList.toggle("no-pct", false); labels(d); void dom.cg.offsetWidth; Engine.wake(); return true;
  }
  function labels(d) {
    if (cv.mode === "run") return; const w = packW(d), chg = d.status === "Charging";
    put(dom.cap, !chg ? "This is how\ncharging looks" : isFast(d) ? "Smart rapid charging\nis on" : "Charging\nis on");
    put(dom.bName, chg ? (isFast(d) ? String(d.chg_tech).replace("SUPERVOOC", "SuperVOOC") : "Charger") : "Preview"); put(dom.bVal, (chg || w ? w.toFixed(w < 10 ? 1 : 0) : "0") + " W");
  }
  const STAGES = ["Opening the\nbattery node", "Reading\nboth cells", "Syncing\nthe log", "Locking\nthe value"];
  function endPlay(skipped) { if (!cv.on || cv.out) return; cv.out = performance.now(); cv.skipped = !!skipped; dom.cg.classList.remove("text"); if (cv.o && cv.o.leave) cv.o.leave(!!skipped); }
  function chargeFrame(now) {
    const t = (now - cv.t0) / 1000, run = cv.mode === "run", t1 = run ? 0.05 : 0.86, a = t - t1, out = cv.out ? clamp((now - cv.out) / 480, 0, 1) : 0, vis = 1 - ease(out), u = cv.u;
    if (out >= 1) { cv.on = false; cv.dim = 0; dom.cg.className = ""; root.classList.remove("lg-charging"); dirty = true; if (cv.o && cv.o.done) cv.o.done(cv.skipped); return; }
    const grow = 1 - Math.pow(1 - clamp(a / 0.85, 0, 1), 3), pw = ease((a - 1.15) / 0.75) * vis, w = a - 2.15, slow_ = reduce();
    u.t = t; cv.dim = ease((t - t1 + 0.32) / 0.85) * vis; if (t > t1 - 0.36) root.classList.toggle("lg-charging", !cv.out);
    u.C = [G.cx, G.cy, G.cr * (0.655 + 0.345 * grow), clamp(a / 0.45, 0, 1) * vis]; u.V = [(92 - (a - 1.5) * 90) * Math.PI / 180, pw, slow_ ? 0 : pw, cv.dim];
    u.P = [!slow_ && w > 0 ? w % 2.03 + 0.001 : 0, 0, clamp(t / 1.02, 0, 1), run ? 0 : Math.sin(clamp(t / 1.05, 0, 1) * Math.PI) * vis];
    if (a > 0.16 && !cv.out && !dom.cg.classList.contains("text")) dom.cg.classList.add("text");
    let n;
    if (run) {
      const p = clamp((a - 0.35) / 3.5, 0, 1), ok = !cv.o.ready || cv.o.ready(), v = ease(p) * 100, held = p >= 1 && !ok && a < 9;
      if (!cv.end) {
        const st = Math.min(3, Math.floor(p * 4)); if (st !== cv.stage) { cv.stage = st; put(dom.cap, STAGES[st]); put(dom.bName, "Scan"); }
        n = (held ? 99.99 : v).toFixed(2); put(dom.bVal, Math.round(v) + " / 100"); if (p >= 1 && !held) { cv.end = now; cv.val = Number(cv.o.value()); cv.stage = 9; dom.cg.classList.add("final"); put(dom.cap, "Battery\nhealth"); put(dom.bName, "Condition"); put(dom.bVal, cv.o.rating()); }
      }
      if (cv.end) { const k = 1 - Math.pow(1 - clamp((now - cv.end) / 520, 0, 1), 3); n = lerp(100, cv.val, k).toFixed(2); if (now - cv.end > 2200) endPlay(false); }
    } else { const s = Math.min(cv.top || 100, cv.soc + cv.rate * (now - cv.at) / 1000); n = s.toFixed(s >= 100 ? 0 : 2); if (a > 9.6) endPlay(false); }
    if (n !== cv.shown) { cv.shown = n; dom.num.textContent = n; }
    if (!R || R.lost) ringPlain();
  }
  /* the same ring with the 2D canvas: for the small preview, the level gauge, and phones without WebGL */
  function ring2D(g, x, y, r, o) {
    const w = r * (o.w || 0.055), pw = o.pw == null ? 1 : o.pw, a0 = -Math.PI / 2, arc = o.arc == null ? null : clamp(o.arc, 0, 1) * TAU; g.save(); g.translate(x, y); g.lineCap = "round"; g.globalCompositeOperation = "lighter";
    const run = (rad, wid, col, al) => {
      if (arc === null && g.createConicGradient) { const c = g.createConicGradient(o.ang, 0, 0); [[0, 1], [0.17, 0.92], [0.34, 0.34], [0.5, 0.26], [0.66, 0.34], [0.83, 0.92], [1, 1]].forEach(([p, k]) => c.addColorStop(p, `rgba(${col},${(k * al).toFixed(3)})`)); g.strokeStyle = c; }
      else g.strokeStyle = `rgba(${col},${al.toFixed(3)})`;
      g.lineWidth = wid; g.beginPath(); if (arc === null) g.arc(0, 0, rad, 0, TAU); else if (arc > 0.01) g.arc(0, 0, rad, a0, a0 + arc); g.stroke();
    };
    if (arc !== null) { g.strokeStyle = "rgba(255,255,255,.20)"; g.lineWidth = w; g.beginPath(); g.arc(0, 0, r, 0, TAU); g.stroke(); }
    run(r, w * 5, "150,175,255", 0.07 * pw); run(r, w * 3, "170,190,255", 0.11 * pw); run(r, w * 1.8, "205,215,255", 0.17 * pw);
    const e = w * 0.24 * pw; run(r - e, w, "255,40,40", 0.98); run(r, w, "30,235,60", 0.98); run(r + e, w, "50,60,255", 0.98);
    if (o.glit) for (let i = 0; i < 46; i++) {
      const h1 = Math.abs(Math.sin(i * 12.9898) * 43758.5) % 1, h2 = Math.abs(Math.sin(i * 78.233) * 12543.1) % 1, rr = r * (0.52 + 0.42 * ((h1 + o.glit * 0.03) % 1)), an = h2 * TAU, al = Math.pow(0.5 + 0.5 * Math.sin(o.glit * (1.6 + 2 * h2) + i), 3) * pw;
      if (al > 0.05) { g.fillStyle = `rgba(255,255,255,${al.toFixed(2)})`; g.beginPath(); g.arc(Math.cos(an) * rr, Math.sin(an) * rr, 0.5 + 0.7 * h1, 0, TAU); g.fill(); }
    }
    g.restore();
  }
  const canvasFor = c => { const w = c.clientWidth, h = c.clientHeight, d = Math.min(devicePixelRatio || 1, 2.5), W = Math.round(w * d), H = Math.round(h * d); if (!w) return null; if (c.width !== W || c.height !== H) { c.width = W; c.height = H; } const g = c.getContext("2d"); g.setTransform(d, 0, 0, d, 0, 0); g.clearRect(0, 0, w, h); return { g, w, h }; };
  function ringPlain() { const k = canvasFor(dom.cgCv); if (!k) return; k.g.globalAlpha = 1; k.g.fillStyle = `rgba(4,6,14,${(0.82 * cv.dim).toFixed(3)})`; k.g.fillRect(0, 0, k.w, k.h); if (cv.u.C[3] > 0.02) { k.g.globalAlpha = cv.u.C[3]; ring2D(k.g, G.cx, G.cy, cv.u.C[2], { ang: cv.u.V[0], pw: cv.u.V[1], glit: cv.u.t }); } }
  /* level gauge in the overview: drawn when a value changes, never on a timer */
  let gaugeKey = "";
  function gauge() {
    if (!on || !latestData) return; const d = latestData, m = glyphMode, v = m === 1 ? Number(d.bms_health) : m === 2 ? packW(d) : m === 3 ? Number(d.temp_c) : Number(d.capacity), max = m === 2 ? 150 : m === 3 ? 60 : 100;
    const html = `${Math.round(v)}<i>${m === 2 ? "W" : m === 3 ? "\u00B0C" : "%"}</i>`, key = html + d.status + dom.gauge.clientWidth; if (key === gaugeKey || !dom.gauge.clientWidth) return; gaugeKey = key; dom.gaugeT.innerHTML = html;
    const k = canvasFor(dom.gauge); if (k) ring2D(k.g, k.w / 2, k.h / 2, k.w / 2 - 9, { arc: v / max, w: 0.105, pw: d.status === "Charging" ? 1 : 0.62 });
  }
  /* small ring in the Charge animation card. Moves only while charging (or after Play) and on screen. */
  const mini = { vis: true, still: "",
    draw(now, amp, live, L) {
      put(dom.miniT, L.cap + "%"); put(dom.miniS, live ? L.watts + " W" : "Not charging"); const key = amp + "|" + L.cap + dom.miniCv.clientWidth;
      if (amp === 0 && key === this.still) return; this.still = key; const k = canvasFor(dom.miniCv); if (k) ring2D(k.g, k.w / 2, k.h / 2, k.h / 2 - 13, { ang: -now / 1000 * Math.PI / 2, pw: 0.25 + 0.75 * amp, glit: amp > 0.02 ? now / 1000 : 0 });
    } };

  /* ---------------------------------------------------------------- touch --------- */
  /* What a finger does to a piece of glass: it sinks where it is touched, follows the finger a little, and swings back when
     it is released. The liquid below gets the same finger, so both move together. */
  const PRESS = ".btn,.step-btn,.set-go,.bm-btn,button.tag-pill,#hist-list .hist-item,#dr-list .hist-item,#ap-list .hist-item,.glyph-circle,.m-box,.lg-tile,.lg-row,.lg-soc,.lg-search,.set-row[onclick],.lg-mini,.lg-stage", CARD = ".card,.sensor-card";
  const held = new Map();                                    // element -> springs
  function press(e, x, y) {
    let h = held.get(e); const b = e.getBoundingClientRect(); if (!b.width) return null;
    if (!h) { h = { e, s: group({ z: 0, rx: 0, ry: 0, tx: 0, ty: 0 }, 520, 30) }; held.set(e, h); }
    const card = e.matches(CARD), hw = b.width / 2, hh = b.height / 2, D = (card ? 2.4 : 3.6) * (0.4 + 0.6 * P.fx / 100), dx = clamp((x - b.left - hw) / hw, -1, 1), dy = clamp((y - b.top - hh) / hh, -1, 1);
    h.x = x; h.y = y; h.card = card; h.D = D; h.hw = hw; h.hh = hh; for (const n in h.s) { h.s[n].k = 620; h.s[n].c = 40; }
    aim(h.s, { z: card ? 0.35 : 1, rx: -Math.min(card ? 2 : 10, D / hh * 57) * dy, ry: Math.min(card ? 1.6 : 9, D / hw * 57) * dx }); Engine.wake(); return h;
  }
  const pull = d => d / (1 + Math.abs(d) / 26) * 0.42;       // follows less and less, like a rubber band
  function release(h) { if (!h) return; for (const n in h.s) { h.s[n].k = 420; h.s[n].c = h.card ? 26 : 15; } aim(h.s, { z: 0, rx: 0, ry: 0, tx: 0, ty: 0 }); Engine.wake(); }
  function feel(s) {
    let mv = false;
    held.forEach((h, e) => {
      if (stepAll(h.s, s)) { mv = true; const k = h.s, z = k.z.x, st = Math.min(0.05, (Math.abs(k.tx.x) + Math.abs(k.ty.x)) / 260), hz = Math.abs(k.tx.x) >= Math.abs(k.ty.x);
        e.style.transform = `perspective(620px) translate(${k.tx.x.toFixed(2)}px,${k.ty.x.toFixed(2)}px) rotateX(${k.rx.x.toFixed(2)}deg) rotateY(${k.ry.x.toFixed(2)}deg) scale(${(1 - 0.045 * z + (hz ? st : -st * 0.6)).toFixed(4)},${(1 - 0.045 * z + (hz ? -st * 0.6 : st)).toFixed(4)})`; }
      else if (k0(h.s)) { e.style.transform = ""; held.delete(e); }
    });
    segs.forEach(g => { const a = g.L.step(s), b = g.R.step(s), c = g.q.step(s); if (a || b || c) { mv = true; segDraw(g); } }); return mv;
  }
  const k0 = g => { for (const n in g) if (g[n].t !== 0 || g[n].x !== 0) return false; return true; };

  /* Choices (Today / Last 7 days, On / Off ...) are one glass thumb that slides, stretches on the way and can be dragged. */
  let segs = [], segMo = null;
  function buildSegs() {
    segs = [...dom.app.querySelectorAll(".theme-switch")].map(e => { const th = el("i", "lg-thumb"); e.prepend(th); return { e, th, L: new Spring(0, 520, 30), R: new Spring(0, 520, 30), q: new Spring(0, 520, 24), on: null }; });
    segMo = new MutationObserver(l => { const hit = new Set(); l.forEach(m => { const p = m.target.classList.contains("theme-btn") && m.target.closest(".theme-switch"); if (p) hit.add(p); }); hit.forEach(p => segAim(segs.find(g => g.e === p))); });
    segMo.observe(dom.app, { subtree: true, attributes: true, attributeFilter: ["class"] });
  }
  const segDraw = g => { g.th.style.transform = `translateX(${g.L.x.toFixed(2)}px) scaleY(${(1 + 0.07 * g.q.x).toFixed(3)})`; g.th.style.width = Math.max(8, g.R.x - g.L.x).toFixed(2) + "px"; };
  function segAim(g, snap) {
    if (!g || g.drag) return; const b = g.e.querySelector(".theme-btn.active"), w = b && b.offsetWidth; g.th.style.opacity = w ? 1 : 0; if (!w) { g.on = null; return; }
    const l = b.offsetLeft, r = l + w; if (snap || !g.on || reduce()) { g.L.snap(l); g.R.snap(r); segDraw(g); } else { const right = l > g.L.x, k = lerp(320, 210, P.fx / 100), set = (s, t, q) => { s.k = q; s.c = 2 * Math.sqrt(q) * 0.70; s.t = t; }; set(g.L, l, right ? k : 560); set(g.R, r, right ? 560 : k); Engine.wake(); }
    g.on = b;
  }
  const segAll = () => segs.forEach(g => segAim(g, true));

  /* ---------------------------------------------------------------- shapes to aim for ---- */
  function aimAll(snap) {
    const f = snap ? snapTo : aim, W2 = G.PW / 2, top = G.T + 22, bot = G.B - 22;
    if (open) {
      f(rail, { left: G.L, cy: (G.top + G.panB) / 2, hx: W2, hy: (G.panB - G.top) / 2, tap: 0, r: 26 });
      f(logo, { left: G.L, cy: top, hx: W2 - 26, hy: 22 }); f(chev, { left: G.L + G.PW - 44, cy: top, hx: 22, hy: 22 });
      f(foot, { left: G.L, cy: bot, hx: W2 - 26, hy: 22 }); f(moon, { left: G.L + G.PW - 44, cy: bot, hx: 22, hy: 22 });
    } else {
      f(rail, { left: G.L, cy: (G.top + G.railB) / 2, hx: 22, hy: (G.railB - G.top) / 2, tap: 0, r: 22 });
      f(logo, { left: G.L, cy: top, hx: 22, hy: 22 }); f(chev, { left: 60, cy: top, hx: 14, hy: 14 });
      f(foot, { left: G.L, cy: bot, hx: 22, hy: 22 }); f(moon, { left: G.L, cy: G.B - 74, hx: 22, hy: 22 });
    }
    f(pane, { a: open ? 0 : 1, x: open ? 26 : 0 });
  }
  /* the edge that leads is stiffer than the edge that follows: the lens stretches on its way like a drop */
  function lensTo(x, y, w, h, r, snap) {
    const e = lens, lead = 480, lag = lerp(330, 190, P.fx / 100), c = k => 2 * Math.sqrt(k) * 0.70, set = (s, t, k) => { s.k = k; s.c = c(k); if (snap) s.snap(t); else s.t = t; };
    const right = x + w > e.R.x, down = y + h > e.B.x;
    set(e.L, x, right ? lag : lead); set(e.R, x + w, right ? lead : lag); set(e.T, y, down ? lag : lead); set(e.B, y + h, down ? lead : lag); set(e.r, r, 260);
    if (snap) e.a.snap(1); else e.a.t = 1; wake();
  }
  function lensHome(snap) {                                  // where the lens belongs for the current section
    if (open) {
      const t = dom.home.hidden ? null : dom.home.querySelector(`[data-nav="${active}"]`); if (!t) { lens.a.t = 0; return wake(); }
      lensOn(t, snap);
    } else { const i = NAV.findIndex(n => n.id === active), y = G.ys[Math.max(0, i)]; if (y < 0) { lens.a.t = 0; return wake(); } lensTo(12, y - 18, 36, 36, 18, snap); }
  }
  /* layout position, not the painted one: the element may be tilted or sliding in at this moment */
  function lensOn(t, snap) { let x = 0, y = 0, e = t; while (e && e !== dom.nav) { x += e.offsetLeft; y += e.offsetTop - (e === dom.panel ? e.scrollTop : 0); e = e.offsetParent; } const w = t.offsetWidth, h = t.offsetHeight; lensTo(x, y, w, h, t.classList.contains("lg-tile") ? 18 : h / 2, snap); }

  /* the bar grows out of one round button, like the recorder of the reference */
  function unfold() {
    if (reduce()) { aimAll(true); return lensHome(true); } const top = G.T + 22;
    snapTo(rail, { left: G.L, cy: G.top + 22, hx: 22, hy: 22, tap: 0, r: 22 }); [logo, chev, moon, foot].forEach(g => snapTo(g, { left: 12, cy: top, hx: 18, hy: 18 })); lens.a.snap(0); pane.a.snap(0); pane.x.snap(18);
    aimAll(); rail.hy.v = 900; lensHome(); lens.a.x = 0; splash(30, top, -0.8, 8);
  }

  /* ---------------------------------------------------------------- label and quick look ---- */
  function showTip(i, y) {
    const n = NAV[i]; if (dom.tip._i !== i) { dom.tip._i = i; dom.tip.textContent = n.n; dom.tip._w = dom.tip.offsetWidth; }
    if (!sideOn) { snapTo(side, { left: 34, cy: y, hx: 8, hy: 10, r: 15 }); sideOn = true; }
    sideWant = "tip"; aim(side, { left: 68, cy: y, hx: dom.tip._w / 2 + 2, hy: 16, r: 16 });
    dom.tip.style.top = y - 16 + "px"; dom.tip.classList.add("on"); dom.peek.classList.remove("on"); wake();
  }
  function hideSide() { if (!sideOn && !sideWant) return; sideWant = ""; aim(side, { left: 30, hx: 7, hy: 9, r: 9 }); dom.tip.classList.remove("on"); dom.peek.classList.remove("on"); wake(); }
  function showPeek(html, y, go) {
    dom.peek.innerHTML = html; dom.peek._go = go; const w = dom.peek.offsetWidth, h = dom.peek.offsetHeight, cy = clamp(y, G.top + h / 2, G.B - h / 2);
    if (!sideOn) { snapTo(side, { left: 34, cy: y, hx: 8, hy: 10, r: 15 }); sideOn = true; }
    sideWant = "peek"; aim(side, { left: 68, cy, hx: w / 2, hy: h / 2, r: 22 });
    dom.peek.style.top = cy - h / 2 + "px"; dom.tip.classList.remove("on"); dom.peek.classList.add("on"); wake();
  }
  const line = (a, b) => `<div><span>${escHtml(a)}</span><b>${escHtml(b)}</b></div>`;
  const txt = id => { const e = $(id); return e ? e.textContent.trim() : "--"; };
  function peekFor(id) {
    const d = latestData, head = `<h3>${navBy(id) ? navBy(id).n : "Battery"}</h3>`; if (!d) return "";
    const W = Math.abs(Number(d.is_dual_cell) ? Number(d.pack_power_w != null ? d.pack_power_w : d.power_w * 2) : Number(d.power_w || 0));
    if (id === "soc") return `<h3>${escHtml(d.status || "Battery")}</h3>` + line("Level", d.capacity + "%") + line("Power", W.toFixed(1) + " W") + line("Temperature", Number(d.temp_c || 0).toFixed(1) + " \u00B0C") + (Number(d.eta_sec) > 0 ? line("Full in", fmtEta(d.eta_sec)) : "");
    if (id === "overview") return head + line("Health", txt("m-fcc")) + line("Capacity", d.fcc_mah + " mAh") + line("Cycles", d.cycles);
    if (id === "drain") return mon ? head + line("Screen on", voice(fmtDur(mon.day.on))) + line("Screen off", voice(fmtDur(mon.day.off))) + line("Average", maTxt(mon.day.ma)) : "";
    if (id === "apps") { const r = apData && apData.r && apData.r.day ? apData.r.day : null; return r && r.rows.length ? head + r.rows.slice(0, 3).map(x => line(typeof appName === "function" ? appName(x) : x.p || x.u, Math.round(x.m / (r.tot || 1) * 100) + "%")).join("") : ""; }
    if (id === "sessions") { const L = lastSessions(3); return L.length ? head + L.map(s => line(hhmm(s.unplug) + "  " + s.unplug_cap + "\u2192" + s.end_cap + "%", voice(fmtDur(s.sec)))).join("") : ""; }
    if (id === "logs") { const H = (d.history || []).slice(0, 3); return H.length ? head + H.map(x => line(String(x.range || "").replace("->", "\u2192"), "+" + Number(x.wh || 0).toFixed(1) + " Wh")).join("") : ""; }
    return "";
  }
  const lastSessions = n => mon ? mon.cs.filter(s => s.st !== "charging" && (s.st !== "completed" || s.sec >= 600)).slice(-n).reverse() : [];

  /* ---------------------------------------------------------------- moving around ---- */
  const titleOf = () => navBy(active) ? navBy(active).n : "Overview";
  function setActive(id, quiet) {
    if (!navBy(id) || id === "search") return; const same = active === id; active = id; lsSet("pwr_glass_at", id);
    dom.items.concat([...dom.panel.querySelectorAll(".lg-home [data-nav]")]).forEach(b => { const a = b.dataset.nav === id; b.classList.toggle("on", a); if (a) b.setAttribute("aria-current", "page"); else b.removeAttribute("aria-current"); });
    dom.title.firstElementChild.textContent = titleOf(); if (!same || !quiet) lensHome();
  }
  let spyOff = 0, byHand = false;
  function go(id) {
    const n = navBy(id); if (!n || !n.tab) return;
    byHand = false; const change = curTab() !== n.tab; spyOff = performance.now() + (change ? 250 : 700);
    if (change) { setTab(n.tab); dom.app.animate && !reduce() && dom.app.animate([{ opacity: 0, transform: "translateY(10px)" }, { opacity: 1, transform: "none" }], { duration: 240, easing: "cubic-bezier(.2,.8,.2,1)" }); }
    const s = $(n.sec), first = [...dom.app.children].find(c => c.offsetHeight > 0 && c.tagName === "SECTION");
    dom.app.scrollTo({ top: !s || s === first ? 0 : Math.max(0, s.offsetTop - 10), behavior: change || reduce() ? "auto" : "smooth" });
    setActive(id);
  }
  function spy() {                                          // the lens follows what you scroll to
    if (!byHand || performance.now() < spyOff || open) return; const tab = curTab(), y = dom.app.scrollTop, end = y + dom.app.clientHeight >= dom.app.scrollHeight - 4; let best = null;
    NAV.forEach(n => { if (n.tab !== tab) return; const s = $(n.sec); if (s && s.offsetHeight && (s.offsetTop - 120 <= y || (end && s.offsetTop < y + dom.app.clientHeight * 0.55))) best = n.id; });
    if (best && best !== active) setActive(best);
  }

  function toggle(v, focus) {
    if (open === v) return; open = v; hideSide(); bul.a.t = 0;
    root.classList.toggle("lg-open", v); dom.chev.setAttribute("aria-expanded", String(v)); dom.chev.setAttribute("aria-label", v ? "Close the menu" : "Open the menu");
    dom.panel.setAttribute("aria-hidden", String(!v)); dom.panel.inert = !v; dom.rail.inert = v;
    const bounce = lerp(1, 0.72, P.fx / 100); [rail, logo, foot, chev, moon].forEach(g => { for (const n in g) if (n !== "tap") g[n].c = 2 * Math.sqrt(g[n].k) * 0.86 * (0.35 + 0.65 * bounce); });
    if (v) rail.tap.snap(0); aimAll(); rail.tap.v = v ? -900 * P.fx / 100 : 500 * P.fx / 100;       // top edge runs ahead, the bottom pours after it
    splash(v ? G.L + G.PW * 0.5 : 30, G.T + (v ? G.H * 0.3 : 22), v ? -0.45 : 0.4, 9);
    if (v) { fillPanel(); } else { dom.search.value = ""; find(""); dom.search.blur(); }
    lensHome(); if (v && focus) setTimeout(() => dom.search.focus(), 260);
    wake();
  }
  function act(t) {                                         // a tile, row, result or session was chosen
    const id = t.dataset.nav, sid = Number(t.dataset.sid || 0), target = t.dataset.goto;
    lensOn(t);
    setTimeout(() => {
      if (!on) return;
      if (t.dataset.act === "scan") { toggle(false); setTimeout(() => Run.start(), 320); return; }
      if (sid) { active = "sessions"; toggle(false); go("drain"); setTimeout(() => { if (on) pickSession(sid); }, 120); return; }
      if (id) { active = id; toggle(false); go(id); }
      if (target) flash(target);
    }, 170);
  }
  function flash(id) { setTimeout(() => { const s = $(id); if (!s) return; spyOff = performance.now() + 900; const r = s.closest(".set-row, .lg-slide, .card") || s; dom.app.scrollTo({ top: Math.max(0, dom.app.scrollTop + r.getBoundingClientRect().top - G.top - 60), behavior: "smooth" }); r.classList.add("lg-hit"); setTimeout(() => r.classList.remove("lg-hit"), 1500); }, 160); }

  /* search: sections and every single setting, by the words a person would type */
  const INDEX = [
    ["Battery health", "overview", "", "condition rating fcc soh capacity wear"], ["Power and current", "overview", "t-pwr", "watt ampere flow voltage"], ["Temperature", "overview", "t-temp", "thermal heat"], ["Energy tank", "overview", "sec-tank", "watt hour wh internal resistance"],
    ["Battery level today", "drain", "", "monitor chart hour week"], ["Screen time", "drain", "mon-act-chart", "screen on off"], ["App battery use", "apps", "", "per app usage"], ["Sessions", "sessions", "", "discharge recent clear history"],
    ["Charge logs", "logs", "", "wh history reset"], ["Charge animation", "wave", "", "ring ripple vibrate haptic play plug in"], ["Background", "glass", "lg-scenes", "picture scene stones meadow dusk night"], ["Interface", "settings", "ui-glass", "original glass design switch theme"], ["Dual-cell charging", "settings", "dual-auto", "2s cells"],
    ["Temperature offset", "settings", "set-temp-val", "calibrate"], ["Design capacity", "settings", "set-des-input", "mah"], ["Scan vibration", "settings", "vib-on", "haptics"], ["Scan sound", "settings", "snd-on", "ticks volume"],
    ["Health source", "settings", "hm-auto", "bms real wh auto"], ["Drain log", "settings", "dl-on", "logging record"], ["Per-app stats", "settings", "ap-on", "apps collector"], ["Node diagnostics", "settings", "diag-pill", "sysfs paths raw"],
    ...PARAMS.map(p => [p.n, "glass", "lg-" + p.k, p.t]), ["Frame check", "glass", "lg-fps", "fps performance test"]
  ];
  function find(q) {
    q = q.trim().toLowerCase(); const f = dom.found; dom.home.hidden = !!q; f.hidden = !q; if (!q) { if (open) lensHome(); return; }
    const hit = INDEX.map(r => { const n = r[0].toLowerCase(); return [n.startsWith(q) ? 0 : n.includes(q) ? 1 : (r[3] + " " + r[1]).toLowerCase().includes(q) ? 2 : 9, r]; }).filter(x => x[0] < 9).sort((a, b) => a[0] - b[0]).slice(0, 8);
    f.innerHTML = hit.length ? hit.map(([, r]) => `<button class="lg-row" data-nav="${r[1]}" data-goto="${r[2]}">${ico(r[1], 18)}<span>${r[0]}</span><em>${r[0] === navBy(r[1]).n ? "" : navBy(r[1]).n}</em></button>`).join("") : `<p>Nothing matches. Try \u201Cscreen\u201D, \u201Csound\u201D or \u201Cblur\u201D.</p>`;
    const first = f.querySelector(".lg-row"); if (first) lensOn(first); else { lens.a.t = 0; wake(); }
  }

  /* ---------------------------------------------------------------- live values -- */
  function fillPanel() {
    const put = (k, v) => { const e = dom.live[k]; if (e && e.textContent !== v) e.textContent = v; }, d = latestData;
    if (d) { put("overview", Number(d.headline_health != null ? d.headline_health : d.bms_health || 0).toFixed(1) + "%"); put("logs", (d.history || []).length ? String((d.history || []).length) : ""); if (dom.live.logs) dom.live.logs.classList.toggle("n", !!dom.live.logs.textContent); }
    if (mon) {
      const H = headSession(), L = lastSessions(3); put("drain", H ? rateOf(H.used, H.sec) + "%/h" : ""); const day = new Date().toDateString(), n = mon.cs.filter(s => new Date((s.unplug || s.start) * 1000).toDateString() === day).length; put("sessions", n ? n + " today" : "");
      const html = L.map(s => `<button class="lg-row lg-ses" data-sid="${s.id}"><span>${s.unplug_cap}\u2192${s.end_cap}%</span><em>${voice(fmtDur(s.sec))}${isNaN(parseFloat(rateOf(s.used, s.sec))) ? ", too short to rate" : ` at ${rateOf(s.used, s.sec)}%/h`}</em></button>`).join("") || `<p>Sessions of 10 minutes or more appear here.</p>`;
      if (dom.latest._h !== html) { dom.latest._h = html; dom.latest.innerHTML = html; }
    }
    const a = apData && apData.r && apData.r.day && apData.r.day.rows[0]; put("apps", a && typeof appName === "function" ? String(appName(a)).slice(0, 13) : "");
    put("glass", P.fx + "%");
  }
  let wasChg = null;
  const fill = (e, v) => { const t = clamp(v, 0, 100).toFixed(1) + "%"; if (e && e._v !== t) { e._v = t; e.style.setProperty("--v", t); } };
  function onData(d) {
    const plug = d.status === "Charging"; if (wasChg === false && plug && autoPlay() && !Run.active && !document.hidden) play("charge"); wasChg = plug;
    if (cv.on) { socFrom(d); labels(d); } gauge(); root.classList.toggle("lg-chg", plug);
    fill(dom.tankFill, Number(d.est_full_wh) / Number(d.design_wh || 17.41) * 100); fill(dom.chgFill, Math.max(4, Number(d.session_delta_cap || 0) * 10));
    const chg = d.status === "Charging", num = dom.soc.firstElementChild, c = String(d.capacity); if (num.textContent !== c) num.textContent = c;
    dom.soc.style.setProperty("--soc", clamp(Number(d.capacity) || 0, 0, 100)); dom.soc.classList.toggle("chg", chg);
    const st = dom.nav.querySelector(".lg-status"), a = `${d.capacity}% ${String(d.status || "").toLowerCase()}`, b = Number(d.temp_c || 0).toFixed(1) + " \u00B0C" + (chg && Number(d.eta_sec) > 0 ? ", full in " + fmtEta(d.eta_sec) : ", synced " + String(d.synced_at || "").slice(0, 5));
    if (st.firstElementChild.textContent !== a) st.firstElementChild.textContent = a; if (st.lastElementChild.textContent !== b) st.lastElementChild.textContent = b;
    const sub = (Number(d.is_dual_cell) ? "Dual-cell" : "Single cell") + ", synced " + (d.synced_at || "now"), t = dom.title.lastElementChild; if (t.textContent !== sub) t.textContent = sub;
    dom.items[5].classList.toggle("live", chg); dom.items[2].classList.toggle("warn", Number(d.daemon_alive) !== 1 && Number(d.drainlog) !== 0);
    if (open) fillPanel();
    if (sync && typeof d.glass === "string") { sync = false; if (Number(lsGet("pwr_glass_dirty", 0))) saveSoon(0); else if (d.glass && d.glass !== OLD && d.glass !== packed()) { unpack(d.glass); lsSet("pwr_glass", packed()); showParams(); restyle(); } }
  }
  let sync = true;
  const onDrain = () => { if (open) fillPanel(); };
  const onTab = t => { dom.sec.classList.toggle("hidden", t !== "settings"); if (t === "settings") { prevDirty = true; wake(); } segAll(); if (t === "all") { gaugeKey = ""; gauge(); mini.still = ""; Engine.wake(); } };

  /* ---------------------------------------------------------------- sliders ------ */
  let saveT = 0;
  function saveSoon(ms = 500) { lsSet("pwr_glass", packed()); lsSet("pwr_glass_dirty", 1); clearTimeout(saveT); saveT = setTimeout(() => { const v = packed(); setConfig("GLASS", v, true).then(ok => { if (ok && v === packed()) lsSet("pwr_glass_dirty", 0); }); }, ms); }
  function showParams() { PARAMS.forEach(p => { const i = $("lg-" + p.k), v = P[p.k]; i.value = v; i.style.setProperty("--f", (v - p.lo) / (p.hi - p.lo)); $("lgv-" + p.k).textContent = v + p.u; }); }
  function restyle() {
    const s = root.style, t = 1 - P.trans / 100; s.setProperty("--lg-tile", (0.065 * (0.45 + 0.55 * t)).toFixed(3)); s.setProperty("--lg-line", (0.10 + 0.14 * P.refl / 100 * (0.5 + 0.5 * t)).toFixed(3)); s.setProperty("--lg-shine", (0.22 * P.refl / 100).toFixed(3));
    const K = look(); s.setProperty("--lg-fb", `rgba(${K.smoke.map(v => Math.round(v * 255)).join(",")},${(noGL ? K.film * K.A[1] : P.film / 100 * t).toFixed(2)})`); s.setProperty("--lg-fbb", P.blur + "px"); prevDirty = true; wake();
  }

  /* Real frame times of this phone: every requestAnimationFrame interval while the menu moves and the page scrolls. */
  let testing = false;
  async function frameTest() {
    if (testing) return; testing = true; const out = $("lg-fps"), T = []; out.textContent = "Measuring..."; const wasTab = active; let last = 0, run = true;
    const loop = t => { if (last) T.push(t - last); last = t; if (run) requestAnimationFrame(loop); }; requestAnimationFrame(loop);
    const nap = ms => new Promise(r => setTimeout(r, ms));
    go("overview"); await nap(250);
    for (let i = 0; i < 3 && on; i++) { const x = G.px + 60 + i * 70, y = G.H * (0.35 + 0.12 * i); touch("t", x, y, 1); for (let k = 0; k < 14 && on; k++) { await nap(16); touch("t", x + k * 5, y + k * 6, 0); } touch("t", x + 70, y + 84, -1); await nap(110); }
    for (let i = 0; i < 2 && on; i++) { toggle(true); await nap(620); toggle(false); await nap(520); }
    if (on) { go("drain"); await nap(200); const t0 = performance.now(), max = Math.max(1, dom.app.scrollHeight - dom.app.clientHeight); await new Promise(r => (function f() { const k = (performance.now() - t0) / 1300; dom.app.scrollTop = max * (0.5 - 0.5 * Math.cos(Math.min(1, k) * TAU)); k < 1 && on ? requestAnimationFrame(f) : r(); })()); }
    run = false; testing = false; if (!on) return; go(wasTab);
    const s = T.slice(3).sort((a, b) => a - b), avg = s.reduce((a, b) => a + b, 0) / s.length, late = s.filter(x => x > 25).length, p99 = s[Math.floor(s.length * 0.99)];
    const m = `${Math.round(1000 / avg)} fps average, ${late} of ${s.length} frames late, slowest 1% ${p99.toFixed(1)} ms` + (moveScale < 1 ? `, moving glass drawn at ${moveScale * 100}% resolution` : ""); out.textContent = m; Glass.lastTest = { frames: s.length, avg, late, p99, max: s[s.length - 1] }; return Glass.lastTest;
  }

  /* ---------------------------------------------------------------- input -------- */
  function listen() {
    ac = new AbortController(); const o = { signal: ac.signal }, on_ = (t, ev, fn, x) => t.addEventListener(ev, fn, Object.assign({}, o, x)), PC = { passive: true, capture: true };
    const near = y => { let b = 0; G.ys.forEach((v, i) => { if (Math.abs(v - y) < Math.abs(G.ys[b] - y)) b = i; }); return b; };

    /* 1. every finger, anywhere: liquid, light and the piece of glass under it. Passive, so scrolling never waits for it. */
    const beam = (x, y, k) => { if (light.z.x < 0.02) { light.x.snap(x); light.y.snap(y); } light.x.t = x; light.y.t = y; light.z.t = k; light.w.t = k; };
    const hold = new Map();                                  // pointer id -> pressed piece
    const live = e => !cv.on && !(e.target.closest && e.target.closest("#run"));
    on_(window, "touchstart", e => { if (live(e)) for (const t of e.changedTouches) touch(t.identifier, t.clientX, t.clientY, 1); }, PC);
    on_(window, "touchmove", e => { for (const t of e.changedTouches) touch(t.identifier, t.clientX, t.clientY, 0); const t = e.touches[0]; if (light.z.t > 0) beam(t.clientX, t.clientY, 1); }, PC);
    const lift = e => { for (const t of e.changedTouches) touch(t.identifier, t.clientX, t.clientY, -1); if (!e.touches.length) { light.z.t = light.w.t = 0; if (on) Engine.wake(); } };
    on_(window, "touchend", lift, PC); on_(window, "touchcancel", lift, PC);
    on_(window, "pointerdown", e => {
      if (!live(e)) return; beam(e.clientX, e.clientY, 1); if (e.pointerType === "mouse") touch("m", e.clientX, e.clientY, 1);
      const t = e.target.closest ? e.target.closest(PRESS) || (e.target.closest(".theme-switch,input,.lg-ri,.lg-round") ? null : e.target.closest(CARD)) : null;
      if (t && t.matches(".lg-chev,.lg-moon") === false) { const h = press(t, e.clientX, e.clientY); if (h) hold.set(e.pointerId, h); } else Engine.wake();
      const g = e.target.closest && e.target.closest(".lg-round"); if (g) { const s = g === dom.chev ? chev : moon, v = open ? 25 : g === dom.chev ? 17 : 25; s.hx.t = s.hy.t = v; s.left.t -= open ? 3 : 3; hold.set(e.pointerId, { round: true }); Engine.wake(); }
    }, PC);
    on_(window, "pointermove", e => {
      if (e.pointerType === "mouse" && sea.f.has("m")) { touch("m", e.clientX, e.clientY, 0); if (light.z.t > 0) beam(e.clientX, e.clientY, 1); }
      const h = hold.get(e.pointerId); if (!h || h.round) return; const k = h.card ? 0.12 : 1; aim(h.s, { tx: pull(e.clientX - h.x) * k, ty: pull(e.clientY - h.y) * k }); Engine.wake();
    }, PC);
    const let_ = e => { if (e.pointerType === "mouse") { touch("m", e.clientX, e.clientY, -1); light.z.t = light.w.t = 0; } const h = hold.get(e.pointerId); hold.delete(e.pointerId); if (!h) return; if (h.round) { aimAll(); wake(); } else release(h); };
    on_(window, "pointerup", let_, PC); on_(window, "pointercancel", let_, PC); on_(window, "blur", () => { hold.forEach(h => h.round || release(h)); hold.clear(); sea.f.clear(); light.z.t = light.w.t = 0; });

    /* 2. choices: tap, or drag the thumb */
    let sg = null;
    on_(dom.app, "pointerdown", e => { const p = e.target.closest(".theme-switch"), g = p && segs.find(x => x.e === p); if (!g) return; sg = { g, id: e.pointerId, x: e.clientX, from: e.target.closest(".theme-btn"), drag: false }; g.q.t = 1; Engine.wake(); });
    on_(window, "pointermove", e => {
      if (!sg || e.pointerId !== sg.id) return; const g = sg.g, b = g.e.getBoundingClientRect(), x = clamp(e.clientX - b.left, 6, b.width - 6);
      if (!sg.drag) { if (Math.abs(e.clientX - sg.x) < 7) return; sg.drag = g.drag = true; }
      const t = btnAt(g, x), w = t.offsetWidth / 2, c = clamp(x, w + 2, b.width - w - 2), r = c > (g.L.x + g.R.x) / 2; g.L.k = r ? 300 : 700; g.R.k = r ? 700 : 300; g.L.c = g.R.c = 36; g.L.t = c - w; g.R.t = c + w; sg.to = t; Engine.wake();
    }, { passive: true });
    const btnAt = (g, x) => { let n = null, d = 1e9; g.e.querySelectorAll(".theme-btn").forEach(b => { const k = Math.abs(b.offsetLeft + b.offsetWidth / 2 - x); if (k < d) { d = k; n = b; } }); return n; };
    const segEnd = e => { if (!sg || e.pointerId !== sg.id) return; const s = sg; sg = null; s.g.q.t = 0; s.g.drag = false; if (s.drag && e.type === "pointerup" && s.to && s.to !== s.from) s.to.click(); segAim(s.g); Engine.wake(); };
    on_(window, "pointerup", segEnd); on_(window, "pointercancel", segEnd);

    /* 3. rail: slide a finger along it and it swells, names itself and lets go on release; hold for a quick look */
    let press_ = null;
    on_(dom.rail, "pointerdown", e => {
      if (open) return; const i = near(e.clientY); press_ = { id: e.pointerId, i, y: e.clientY, held: false, tip: 0 }; try { dom.rail.setPointerCapture(e.pointerId); } catch (x) {}
      if (Math.abs(bul.a.x) < 0.3) bul.y.snap(e.clientY); bul.y.t = e.clientY; bul.a.t = 7 * (0.45 + 0.55 * P.fx / 100);
      press_.tip = setTimeout(() => press_ && showTip(press_.i, G.ys[press_.i]), sideOn ? 0 : 60);
      press_.hold = setTimeout(() => { if (!press_) return; const id = NAV[press_.i].id, h = peekFor(id); if (h) { press_.held = true; showPeek(h, G.ys[press_.i], () => go(id)); } }, 420); wake();
    });
    on_(dom.rail, "pointermove", e => {
      if (!press_ || e.pointerId !== press_.id) return; bul.y.t = clamp(e.clientY, G.top + 10, G.railB - 10); const i = near(e.clientY);
      if (Math.abs(e.clientY - press_.y) > 10) clearTimeout(press_.hold);
      if (i !== press_.i) { press_.i = i; press_.held = false; showTip(i, G.ys[i]); const n = NAV[i]; if (n.id !== "search") lensTo(12, G.ys[i] - 18, 36, 36, 18); } wake();
    });
    const drop_ = e => {
      if (!press_ || e.pointerId !== press_.id) return; const p = press_; press_ = null; clearTimeout(p.tip); clearTimeout(p.hold); bul.a.t = 0; wake();
      if (e.type === "pointercancel") { hideSide(); return lensHome(); }
      if (p.held) return lensHome();
      const n = NAV[p.i]; if (n.id === "search") { hideSide(); return toggle(true, true); }
      if (!sideOn) showTip(p.i, G.ys[p.i]); setTimeout(() => { if (sideWant === "tip" && !press_) hideSide(); }, 480); go(n.id);
    };
    on_(dom.rail, "pointerup", drop_); on_(dom.rail, "pointercancel", drop_);
    on_(dom.rail, "click", e => { const b = e.target.closest("[data-nav]"); if (b && e.detail === 0) b.dataset.nav === "search" ? toggle(true, true) : go(b.dataset.nav); });   // keyboard and screen readers
    on_(dom.rail, "contextmenu", e => e.preventDefault());
    on_(dom.chev, "click", () => toggle(!open)); on_(dom.scrim, "click", () => { if (sideWant === "peek") hideSide(); else toggle(false); });
    on_(dom.moon, "click", () => setScene(SCENES[(SCENES.findIndex(s => s[0] === scene) + 1) % SCENES.length][0]));
    on_(dom.soc, "click", () => { if (open) { active = "overview"; toggle(false); return go("overview"); } if (sideWant === "peek") return hideSide(); const h = peekFor("soc"); if (h) showPeek(h, G.B - 22, () => go("overview")); });
    on_(dom.peek, "click", () => { const f = dom.peek._go; hideSide(); if (f) f(); });
    on_(document, "pointerdown", e => { if (sideWant === "peek" && !dom.peek.contains(e.target) && !dom.soc.contains(e.target) && !dom.rail.contains(e.target)) hideSide(); }, PC);

    /* 4. panel: the lens runs to whatever the finger is on */
    let on2 = null; const over = e => { const t = document.elementFromPoint(e.clientX, e.clientY); return t && dom.panel.contains(t) ? t.closest("[data-nav],[data-act],[data-sid]") : null; };
    on_(dom.panel, "pointerdown", e => { const t = over(e); if (!t) return; on2 = t; lensOn(t); });
    on_(dom.panel, "pointermove", e => { if (!on2) return; const t = over(e); if (t && t !== on2) { on2 = t; lensOn(t); } });
    on_(dom.panel, "pointerup", e => { const t = on2; on2 = null; if (t && over(e) === t) act(t); else if (t) lensHome(); }); on_(dom.panel, "pointercancel", () => { on2 = null; lensHome(); });
    on_(dom.panel, "click", e => { const t = e.target.closest("[data-nav],[data-act],[data-sid]"); if (t && e.detail === 0) act(t); });
    on_(dom.search, "input", () => find(dom.search.value));
    on_(dom.search, "keydown", e => { if (e.key === "Enter") { const f = dom.found.querySelector(".lg-row"); if (f) { dom.search.blur(); act(f); } } });
    on_(document, "keydown", e => { if (e.key === "Escape") { if (cv.on) endPlay(true); else if (sideWant) hideSide(); else if (open) toggle(false); } });
    // swipe from the rail to the right opens the menu, to the left closes it
    let sx = 0, sy = 0; on_(window, "touchstart", e => { sx = e.touches[0].clientX; sy = e.touches[0].clientY; }, { passive: true });
    on_(window, "touchend", e => { const t = e.changedTouches[0], dx = t.clientX - sx; if (cv.on || Math.abs(dx) < 70 || Math.abs(t.clientY - sy) > 45) return; if (!open && dx > 0 && sx < 60) toggle(true); else if (open && dx < 0) toggle(false); }, { passive: true });
    ["touchmove", "wheel", "keydown"].forEach(t => on_(dom.app, t, () => { byHand = true; }, { passive: true }));
    let sp = 0; on_(dom.app, "scroll", () => { if (!sp) sp = requestAnimationFrame(() => { sp = 0; if (on) spy(); }); }, { passive: true });
    on_(dom.panel, "scroll", () => { lensHome(true); const b = dom.panel.getBoundingClientRect(); if (lens.T.t < b.top + 4 || lens.B.t > b.bottom - 4) lens.a.snap(0); wake(); }, { passive: true });

    /* 5. settings */
    PARAMS.forEach(p => on_($("lg-" + p.k), "input", e => { P[p.k] = Math.round(clamp(Number(e.target.value) || 0, p.lo, p.hi)); e.target.style.setProperty("--f", (P[p.k] - p.lo) / (p.hi - p.lo)); $("lgv-" + p.k).textContent = P[p.k] + p.u; restyle(); saveSoon(); }));
    on_(dom.sec.querySelector(".lg-reset"), "click", () => { unpack(DEFAULTS.join(",")); showParams(); restyle(); saveSoon(0); toast("Glass effects reset"); });
    on_(dom.sec.querySelector(".lg-test"), "click", () => frameTest());
    on_($("lg-scenes"), "click", e => { const b = e.target.closest("[data-scene]"); if (b) setScene(b.dataset.scene); });
    const mv = e => { const b = dom.stage.getBoundingClientRect(); drop.x = clamp((e.clientX - b.left) / b.width, 0.08, 0.92); drop.y = clamp((e.clientY - b.top) / b.height, 0.2, 0.8); prevDirty = true; wake(); };
    on_(dom.stage, "pointerdown", e => { drop.hold = true; try { dom.stage.setPointerCapture(e.pointerId); } catch (x) {} mv(e); }); on_(dom.stage, "pointermove", e => { if (drop.hold) mv(e); }); on_(dom.stage, "pointerup", () => { drop.hold = false; }); on_(dom.stage, "pointercancel", () => { drop.hold = false; });
    on_(dom.auto, "click", () => { lsSet("pwr_ring_auto", autoPlay() ? 0 : 1); showAuto(); });
    $("ca-play").addEventListener("click", e => { e.stopImmediatePropagation(); play("charge"); }, Object.assign({ capture: true }, o));
    on_(dom.stop, "click", e => { e.stopPropagation(); endPlay(true); }); on_(dom.cg, "click", () => { if (cv.on && (cv.mode !== "run" || cv.end)) endPlay(cv.mode !== "run"); });
    if (window.IntersectionObserver) { const io = new IntersectionObserver(es => { mini.vis = es[es.length - 1].isIntersecting; if (mini.vis) { mini.still = ""; Engine.wake(); } }); io.observe(dom.mini); ac.signal.addEventListener("abort", () => io.disconnect()); }

    let rz = 0; on_(window, "resize", () => { cancelAnimationFrame(rz); rz = requestAnimationFrame(() => { if (on && measure()) { aimAll(true); if (open) fillPanel(); lensHome(true); segAll(); gauge(); mini.still = ""; wake(); } }); });
    on_(dom.gl, "webglcontextlost", e => { e.preventDefault(); if (R) R.lost = true; root.classList.add("lg-nogl", "lg-ready"); wake(); });
    on_(dom.gl, "webglcontextrestored", async () => { if (!on) return; try { await startGL(); if (!on) return; noGL = false; root.classList.remove("lg-nogl"); G.W = 0; measure(); aimAll(true); lensHome(true); wake(); } catch (x) { R = null; noGL = true; } });
    on_(document, "visibilitychange", () => { if (document.hidden) { sea.until = 0; sea.f.clear(); } else { dirty = prevDirty = true; wake(); } });
  }
  const autoPlay = () => Number(lsGet("pwr_ring_auto", 1)) !== 0;
  const showAuto = () => { dom.auto.textContent = "On plug-in: " + (autoPlay() ? "on" : "off"); };

  /* ---------------------------------------------------------------- scenes ------- */
  /* decoded and scaled away from the main thread, so choosing a background never stalls the page */
  const bits = {};
  async function loadScene(n) {
    if (bits[n]) return bits[n]; const r = await fetch("scene-" + n + ".webp"); if (!r.ok) throw new Error("the picture " + n + " is missing"); const blob = await r.blob(); let b = null;
    try { b = await createImageBitmap(blob, { resizeWidth: 720, resizeHeight: 1560, resizeQuality: "medium" }); if (b.width !== 720) throw 0; }
    catch (x) { const i = new Image(), u = URL.createObjectURL(blob); i.src = u; await i.decode(); b = document.createElement("canvas"); b.width = 720; b.height = 1560; b.getContext("2d").drawImage(i, 0, 0, 720, 1560); URL.revokeObjectURL(u); }
    const s = document.createElement("canvas"); s.width = 18; s.height = 39; const g = s.getContext("2d", { willReadFrequently: true }); g.drawImage(b, 0, 0, 18, 39); need[n] = floor_(g.getImageData(0, 0, 18, 39).data, n);
    return (bits[n] = b);
  }
  /* least even tint (used only without WebGL) that keeps all white and light text above 4.5:1 on this picture */
  function floor_(px, name) {
    const lin = v => { v /= 255; return v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4); }, sm = SMOKE[name].map(v => v * 255), C = [];
    for (let i = 0; i < px.length; i += 4) C.push([px[i], px[i + 1], px[i + 2]]); C.sort((a, b) => (b[0] * 2 + b[1] * 5 + b[2]) - (a[0] * 2 + a[1] * 5 + a[2])); const c = C[Math.floor(C.length * 0.06)];
    for (let a = 0; a < 0.9; a += 0.01) { const m = c.map((v, k) => lin(v * (1 - a) + sm[k] * a)); if (1.05 / (0.2126 * m[0] + 0.7152 * m[1] + 0.0722 * m[2] + 0.05) >= 8.7) return a; } return 0.9;
  }
  const upload = n => { if (R && !R.lost && !R.tex[n] && bits[n]) R.addScene(n, bits[n]); };
  async function startGL() { const r = new Renderer(dom.gl); await r.ready(); R = r; [from, scene].forEach(upload); }
  let picJob = 0;
  function showPic(n, snap) {
    const job = ++picJob, a = dom.pics.find(i => i.classList.contains("on")), b = dom.pics.find(i => i !== a) || dom.pics[0]; if (a && a.dataset.n === n) return Promise.resolve();
    b.dataset.n = n; b.src = "scene-" + n + ".webp"; return b.decode().catch(() => {}).then(() => { if (job !== picJob || !on) return; if (snap) b.style.transition = "none"; b.classList.add("on"); if (a) { a.classList.remove("on"); setTimeout(() => { if (on && !a.classList.contains("on")) { a.removeAttribute("src"); a.dataset.n = ""; } }, 700); } if (snap) requestAnimationFrame(() => { b.style.transition = ""; }); });
  }
  async function setScene(n) {
    n = sceneOf(n); if (n === scene || !on) return; lsSet("pwr_bg", n);
    try { await loadScene(n); if (!on) return; if (from !== scene) { if (R) R.dropScene(from); } from = scene; scene = n; root.dataset.scene = n; upload(n); await showPic(n); if (!on || scene !== n) return; if (noGL || !R) blend.snap(1); else { blend.snap(0); blend.t = 1; } restyle(); marks(); splash(G.W / 2, G.H * 0.42, -0.7, 9); Object.keys(bits).forEach(k => { if (k !== scene && k !== from) { if (bits[k].close) bits[k].close(); delete bits[k]; } }); }
    catch (e) { toast(e.message); }
  }
  function marks() { document.querySelectorAll("#lg-scenes [data-scene]").forEach(b => b.classList.toggle("active", b.dataset.scene === scene)); }

  /* ---------------------------------------------------------------- on / off ----- */
  async function mount(o) {
    if (on) return; on = true; noGL = false; sync = true; wasChg = null; gaugeKey = ""; unpack(lsGet("pwr_glass", "")); const at = lsGet("pwr_glass_at", "overview"); active = "overview"; scene = from = sceneOf(lsGet("pwr_bg", "meadow")); root.dataset.scene = scene; blend.snap(1);
    build(); Hooks.voice = voice; translateStatic();
    try {
      const gl = startGL().catch(e => { noGL = true; R = null; root.classList.add("lg-nogl"); console.warn("glass without WebGL: " + e.message); });
      await Promise.all([loadScene(scene), showPic(scene, true), gl]); if (!on) return; upload(scene);
      measure(); showParams(); restyle(); marks(); showAuto(); listen(); Engine.add(tick);
      Hooks.data.add(onData); Hooks.drain.add(onDrain); Hooks.tab.add(onTab); Hooks.gauge.add(gauge); Hooks.ring = mini; if (latestData) onData(latestData); onTab(curTab());
      const n = navBy(at); if (o && !o.intro && n && n.tab === curTab()) active = at;
      setActive(NAV.find(x => x.tab === curTab()).id, true); root.classList.add("lg-ready");
      if (noGL) { aimAll(true); ride(); lensHome(true); } else { if (o && o.intro) unfold(); else { aimAll(true); lensHome(true); } draw(performance.now()); ride(); if (R.gl.getError()) throw new Error("the GPU refused the glass shader"); }
      segAll(); if (document.fonts && document.fonts.ready) document.fonts.ready.then(() => { if (on) { segAll(); gaugeKey = ""; gauge(); } }); Engine.wake();
    } catch (e) { throw e; }
  }
  function unmount() {
    if (!on) return; on = false; open = false; sideOn = false; sideWant = ""; holed = false; sea.f.clear(); sea.kicks.length = 0; sea.until = 0; sea.live = false; clearTimeout(saveT); if (Number(lsGet("pwr_glass_dirty", 0))) setConfig("GLASS", packed(), true).then(ok => { if (ok) lsSet("pwr_glass_dirty", 0); });
    if (cv.on) { cv.on = false; if (cv.o && cv.o.done) cv.o.done(true); }
    if (ac) ac.abort(); if (segMo) segMo.disconnect(); segs.forEach(g => g.th.remove()); segs = []; held.forEach((h, e) => { e.style.transform = ""; }); held.clear();
    delete root.dataset.scene; Engine.remove(tick); Hooks.data.delete(onData); Hooks.drain.delete(onDrain); Hooks.tab.delete(onTab); Hooks.gauge.delete(gauge); Hooks.voice = Hooks.ring = null;
    statics.forEach(([n, a, b]) => { if (n.data === b) n.data = a; }); statics = []; voiceCache.clear(); undress();
    if (R) R.free(); R = null; if (dom.lg) { dom.app.style.clipPath = ""; dom.lg.remove(); dom.nav.remove(); dom.cg.remove(); dom.sec.remove(); } dom = {}; for (const k in bits) { if (bits[k].close) bits[k].close(); delete bits[k]; } G = {};
    root.classList.remove("lg-open", "lg-ready", "lg-nogl", "lg-charging"); [...root.style].filter(k => k.startsWith("--lg")).forEach(k => root.style.removeProperty(k)); document.querySelector(".app").scrollTop = 0;
  }
  return { mount, unmount, frameTest, play, lastTest: null, get state() { return { on, open, active, settled, scene, params: Object.assign({}, P), scale: moveScale, noGL, liquid: !!(R && R.sea), wet: sea.live, charging: cv.on ? cv.mode : "", held: held.size, guard: guardOn, need: Object.assign({}, need) }; } };
})();
