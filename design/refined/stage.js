/* Stage: one continuous 3D scene behind every screen of the prototype. */
(function () {
  const TAU = Math.PI * 2;
  const clamp = (v, a, b) => Math.max(a, Math.min(b, v));

  function create(canvas, cb) {
    const T = window.THREE, W = 402, H = 874; T.ColorManagement.legacyMode = false;
    const calm = window.matchMedia && matchMedia('(prefers-reduced-motion: reduce)');
    const R = new T.WebGLRenderer({ canvas, alpha: true, antialias: true, powerPreference: 'high-performance' });
    R.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2)); R.setSize(W, H, false);
    R.outputEncoding = T.sRGBEncoding; R.toneMapping = T.ACESFilmicToneMapping; R.toneMappingExposure = 1.06;
    R.localClippingEnabled = true; R.shadowMap.enabled = true; R.shadowMap.type = T.PCFSoftShadowMap;
    const scene = new T.Scene(), cam = new T.PerspectiveCamera(28, W / H, .1, 60); cam.position.z = 9; scene.fog = new T.Fog(0x3d342f, 8.9, 11.5);

    /* studio reflections: softboxes in a dark room */
    const es = new T.Scene(), soft = (c, i, w, h, x, y, z) => { const m = new T.Mesh(new T.PlaneGeometry(w, h), new T.MeshBasicMaterial({ color: new T.Color(c).multiplyScalar(i), side: T.DoubleSide })); m.position.set(x, y, z); m.lookAt(0, 0, 0); es.add(m); };
    es.add(new T.Mesh(new T.SphereGeometry(20, 16, 12), new T.MeshBasicMaterial({ color: 0x1a1c21, side: T.BackSide })));
    soft(0xffffff, 9, 7, 3, 0, 8, 2); soft(0xf3f6ff, 7, 2, 9, -8, 1, 3); soft(0xfff1e0, 5, 1.6, 8, 8, 2, 1); soft(0xdfe8ff, 2.2, 8, 2, 0, 1, 10); soft(0xffffff, 3, 9, 1, 0, -2, -9);
    const pm = new T.PMREMGenerator(R); scene.environment = pm.fromScene(es, .03).texture;

    const key = new T.DirectionalLight(0xf6f9ff, 2.2); key.position.set(3, 5, 5); key.castShadow = true;
    key.shadow.mapSize.set(1024, 1024); key.shadow.radius = 7; key.shadow.bias = -.0006; key.shadow.normalBias = .02;
    Object.assign(key.shadow.camera, { left: -2.4, right: 2.4, top: 2.4, bottom: -2.4, near: .5, far: 16 }); scene.add(key);
    const rim = new T.DirectionalLight(0xdfeaff, 3.4); rim.position.set(-4.5, 1.6, -3.2); scene.add(rim);
    const rim2 = new T.DirectionalLight(0xffffff, 6); rim2.position.set(4.5, 1.2, -3.4); scene.add(rim2);

    /* textures */
    const tex = (w, h, draw, rx, ry) => { const c = document.createElement('canvas'); c.width = w; c.height = h; draw(c.getContext('2d'), w, h); const t = new T.CanvasTexture(c); t.wrapS = t.wrapT = T.RepeatWrapping; t.repeat.set(rx || 1, ry || 1); t.anisotropy = 8; return t; };
    let sd = 7; const rnd = () => (sd = (sd * 16807) % 2147483647) / 2147483647;
    const grain = tex(256, 256, (g, w, h) => { g.fillStyle = '#777'; g.fillRect(0, 0, w, h); for (let i = 0; i < 2600; i++) { const s = 70 + rnd() * 120 | 0; g.fillStyle = `rgb(${s},${s},${s})`; g.beginPath(); g.arc(rnd() * w, rnd() * h, 1.5 + rnd() * 2.6, 0, 7); g.fill(); } }, 5, 3);
    const holes = tex(64, 64, (g) => { g.fillStyle = '#fff'; g.fillRect(0, 0, 64, 64); g.fillStyle = '#111'; [[16, 16], [48, 48]].forEach(([x, y]) => { g.beginPath(); g.arc(x, y, 8, 0, 7); g.fill(); }); }, 46, 14);
    const wood = tex(1024, 1024, (g, w, h) => { g.fillStyle = '#4a3123'; g.fillRect(0, 0, w, h); for (let i = 0; i < 1500; i++) { const y = rnd() * h, d = rnd(); g.strokeStyle = d > .5 ? `rgba(24,14,9,${.06 + rnd() * .16})` : `rgba(150,108,76,${.04 + rnd() * .09})`; g.lineWidth = .6 + rnd() * 2.4; g.beginPath(); g.moveTo(0, y); for (let x = 0; x <= w; x += 64) g.lineTo(x, y + Math.sin(x * .006 + y * .02) * 7); g.stroke(); } for (let y = 0; y < h; y += 256) { g.fillStyle = 'rgba(10,6,4,.6)'; g.fillRect(0, y, w, 3); } }, 1.6, 1.1);
    wood.encoding = T.sRGBEncoding;

    /* depth colours: near is warm, far is cool, the way a depth map is drawn */
    const spectrum = 'vec3 spec(float t){t=clamp(t,0.,1.)*4.;vec3 a=vec3(1.,.27,.2),b=vec3(1.,.72,.12),c=vec3(.2,.9,.48),d=vec3(.08,.85,.86),e=vec3(.1,.55,.95);return t<1.?mix(a,b,t):t<2.?mix(b,c,t-1.):t<3.?mix(c,d,t-2.):mix(d,e,t-3.);}';
    const TINT = { camera: [0xff7a4d, 0x2ee6c8], carafe: [0xffc247, 0xff5c7a], speaker: [0x4fe88f, 0xffb52e], chair: [0xff7d9c, 0x4fe88f], room: [0x35e0d0, 0xff7a4d], scan: [0x37f5c4, 0xff7a4d] }, tint = new T.Color(TINT.camera[0]), tint2 = new T.Color(TINT.camera[1]), tintTo = new T.Color();
    /* a shared "beam" of depth light that any material can receive */
    const U = { uBeam: { value: -9 }, uBeamAmt: { value: 0 }, uDim: { value: 1 }, uMono: { value: 0 }, uDots: { value: 0 }, uWave: { value: 0 }, uDpr: { value: R.getPixelRatio() }, uInv: { value: new T.Matrix4() }, uCap: { value: new T.Vector4(0, 0, 1, 1) }, uHf: { value: 1 }, uDep: { value: 0 }, uTurn: { value: -1 } }; /* uCap: amount, covered angle, round, direction */
    let own = { uFade: { value: 1 }, uHot: { value: 0 }, uChip: { value: new T.Vector4(0, 0, 0, 0) }, uLoc: { value: new T.Matrix4() }, uMend: { value: 0 }, uMark: { value: 0 } };
    const beamed = (m) => { const mine = own; m.side = T.DoubleSide; m.onBeforeCompile = (s) => {
      Object.assign(s.uniforms, U, mine);
      s.vertexShader = s.vertexShader.replace('#include <common>', '#include <common>\nvarying vec3 vWp;').replace('#include <project_vertex>', '#include <project_vertex>\nvWp=(modelMatrix*vec4(transformed,1.)).xyz;');
      s.fragmentShader = s.fragmentShader.replace('#include <common>', '#include <common>\nvarying vec3 vWp;uniform float uBeam,uBeamAmt,uDim,uMono,uDots,uWave,uDpr,uFade,uHot,uHf,uDep,uTurn,uMend,uMark;uniform vec4 uChip;uniform mat4 uInv,uLoc;uniform vec4 uCap;' + spectrum)
        .replace('#include <output_fragment>', 'if(uChip.w>0.){vec3 q=(uLoc*vec4(vWp,1.)).xyz;float cd=length(q-uChip.xyz)+.016*sin(q.x*61.+q.y*23.)+.012*sin(q.y*83.-q.z*37.);if(cd<uChip.w){if((q.y-uChip.y+uChip.w)/(2.*uChip.w)>=uMend*1.02)discard;vec2 mc=fract(gl_FragCoord.xy/(uDpr*5.))-.5;outgoingLight=mix(outgoingLight,vec3(.12,1.,.72)*1.1,uMark*(.22+.78*smoothstep(.3,.2,length(mc))));}}if(uFade<.999&&fract(sin(dot(floor(gl_FragCoord.xy/uDpr/1.5),vec2(12.99,78.23)))*43758.5)>uFade)discard;vec2 cell=fract(gl_FragCoord.xy/(uDpr*7.))-.5;float dt=smoothstep(.24,.12,length(cell));float bd=vWp.x-uBeam;float bl=dot(outgoingLight,vec3(.35))+.05;float bw=exp(-bd*bd*13.);outgoingLight=outgoingLight*uDim+uBeamAmt*(mix(spec(.5-vWp.x*.62),vec3(1.),bw*bw*.25)*bw*(.12+dot(outgoingLight,vec3(.35))*1.5)+spec(.5-vWp.x*.62)*2.1*(.35+.65*smoothstep(1.7,0.,abs(bd)))*dt*.55+vec3(1.)*exp(-bd*bd*2600.));float lm=dot(outgoingLight,vec3(.3,.59,.11));vec3 cool=vec3(.95,.97,1.)*lm*.17,lit=mix(cool,outgoingLight*1.45+vec3(.012),clamp(uHot,0.,1.)),dep=vec3(0.);{float rm=mod(.12-atan(vWp.x-cameraPosition.x,cameraPosition.z-vWp.z),6.28318);float rs=step(rm,uTurn)*smoothstep(0.,.12,rm);dep=mix(vec3(.9,.95,1.)*(.008+lm*.16),spec((distance(vWp,cameraPosition)-.7)/4.6)*(.012+lm*.1+dt*(.12+lm*.95)),rs);}outgoingLight=mix(outgoingLight,mix(lit,dep,uDep),uMono);if(uCap.x>.01&&uHot>.5){outgoingLight*=mix(1.,.4,uCap.x);}float far=distance(vWp,cameraPosition)-7.;float pw=exp(-pow((far-uWave)*2.4,2.));outgoingLight+=uDots*dt*mix(spec((far+.6)/4.6)*pw*.8,spec((far-1.45)/.75)*(.16+pw*1.5),smoothstep(.3,1.,uHot))*step(-.01,uHot);\n#include <output_fragment>');
    }; return m; };
    const mat = (color, rough, metal, o) => beamed(new T.MeshPhysicalMaterial(Object.assign({ color, roughness: rough, metalness: metal }, o || {})));
    const mesh = (g, m, x, y, z, p) => { const o = new T.Mesh(g, m); o.position.set(x || 0, y || 0, z || 0); o.castShadow = o.receiveShadow = true; p.add(o); return o; };
    const rbox = (w, h, d, r, b) => { const s = new T.Shape(), x = w / 2, y = h / 2; s.moveTo(-x + r, -y); s.lineTo(x - r, -y); s.absarc(x - r, -y + r, r, -Math.PI / 2, 0); s.lineTo(x, y - r); s.absarc(x - r, y - r, r, 0, Math.PI / 2); s.lineTo(-x + r, y); s.absarc(-x + r, y - r, r, Math.PI / 2, Math.PI); s.lineTo(-x, -y + r); s.absarc(-x + r, -y + r, r, Math.PI, Math.PI * 1.5); b = b === undefined ? .015 : b; const g = new T.ExtrudeGeometry(s, { depth: Math.max(.001, d - 2 * b), bevelEnabled: b > 0, bevelSize: b, bevelThickness: b, bevelOffset: -b, bevelSegments: 4, curveSegments: 14 }); g.translate(0, 0, -(d - 2 * b) / 2); return g; };
    const lathe = (p, n) => new T.LatheGeometry(p.map((q) => new T.Vector2(q[0], q[1])), n || 96);
    const smooth = (p, n) => new T.SplineCurve(p.map((q) => new T.Vector2(q[0], q[1]))).getPoints(n || 70).map((v) => [Math.max(0, v.x), v.y]);

    /* ---- objects ---- */
    function camera() {
      const g = new T.Group(), silver = mat(0xc9ccd1, .24, 1), black = mat(0x141416, .34, .5), hide = mat(0xc23f22, .62, 0, { bumpMap: grain, bumpScale: .012 }), dark = mat(0x08080a, .3, .4), glass = mat(0x1b2440, .04, .1, { clearcoat: 1, envMapIntensity: 1.7 });
      const lie = (geo) => { geo.rotateX(Math.PI / 2); return geo; };
      const slab = (h, y, m, grow) => { const q = rbox(1.38 + grow, .34 + grow, h, .165 + grow / 2, .012); q.rotateX(Math.PI / 2); return mesh(q, m, 0, y, 0, g); };
      slab(.42, -.07, hide, 0); slab(.17, .225, silver, .012); slab(.07, -.315, silver, .012);
      mesh(rbox(.52, .1, .2, .03, .012), silver, .02, .335, 0, g);
      mesh(rbox(.17, .085, .03, .015), dark, .46, .235, .172, g); mesh(rbox(.14, .06, .012, .01, .003), glass, .46, .235, .19, g);
      mesh(rbox(.1, .06, .03, .012), dark, .06, .24, .172, g); mesh(rbox(.08, .042, .012, .008, .003), glass, .06, .24, .19, g);
      const knob = (r, h, x, y, m) => { mesh(new T.CylinderGeometry(r, r, h, 48), m, x, y, 0, g); for (let i = 0; i < 36; i++) { const a = i / 36 * TAU, b = mesh(new T.BoxGeometry(.006, h * .72, .008), m, x + Math.cos(a) * r, y, Math.sin(a) * r, g); b.rotation.y = -a; } };
      knob(.095, .075, .52, .345, silver); knob(.075, .05, .33, .335, black); knob(.09, .055, -.52, .335, silver);
      mesh(new T.CylinderGeometry(.035, .035, .05, 32), silver, .52, .405, 0, g);
      const lens = new T.Group(); lens.position.set(.02, -.07, .16); g.add(lens);
      mesh(lie(lathe([[.0, 0], [.27, 0], [.285, .012], [.285, .05], [.27, .06], [.25, .06], [.25, .1], [.262, .105], [.262, .2], [.25, .206], [.238, .206], [.238, .25], [.246, .255], [.246, .33], [.236, .34], [.205, .34], [.2, .3], [.165, .27], [.16, .25]])), black, 0, 0, 0, lens);
      mesh(lie(lathe([[.25, 0], [.29, 0], [.294, .01], [.294, .035], [.288, .044], [.25, .044]])), silver, 0, 0, 0, lens);
      mesh(lie(lathe([[.2, .336], [.232, .342], [.236, .336], [.236, .33]])), silver, 0, 0, 0, lens);
      for (let i = 0; i < 54; i++) { const a = i / 54 * TAU, b = mesh(new T.BoxGeometry(.012, .014, .082), black, Math.cos(a) * .264, Math.sin(a) * .264, .153, lens); b.rotation.z = a; }
      mesh(lie(lathe(smooth([[0, .285], [.06, .28], [.12, .264], [.165, .236]], 24))), glass, 0, 0, 0, lens);
      const lever = mesh(rbox(.05, .19, .022, .025, .006), silver, -.44, -.09, .185, g); lever.rotation.z = -.12; mesh(lie(new T.CylinderGeometry(.036, .036, .03, 32)), silver, -.44, -.02, .195, g);
      [-1, 1].forEach((s) => { const l = mesh(new T.TorusGeometry(.03, .008, 12, 32), silver, s * .71, .17, 0, g); l.rotation.y = Math.PI / 2; });
      mesh(lie(new T.CylinderGeometry(.018, .018, .012, 24)), mat(0xd9452e, .3, .1), .3, .02, .172, g);
      return g;
    }
    function carafe() {
      const g = new T.Group(), cer = mat(0xe9e4dc, .32, 0, { clearcoat: .8, clearcoatRoughness: .18 }), oak = mat(0xe0702a, .5, 0), steel = mat(0xd0d3d8, .2, 1);
      mesh(lathe(smooth([[0, -.68], [.3, -.68], [.4, -.63], [.47, -.42], [.43, -.12], [.26, .17], [.155, .34], [.17, .52], [.27, .68], [.255, .685], [.15, .5], [.13, .34], [.2, .15]], 110)), cer, 0, 0, 0, g);
      mesh(lathe(smooth([[.15, .22], [.232, .22], [.205, .33], [.2, .42], [.215, .48], [.16, .48]], 40)), oak, 0, 0, 0, g); mesh(new T.TorusGeometry(.207, .012, 12, 80), steel, 0, .35, 0, g).rotation.x = Math.PI / 2;
      return g;
    }
    function speaker() {
      const g = new T.Group(), alu = mat(0x14a37c, .34, .75, { bumpMap: holes, bumpScale: -.01, roughnessMap: null }), base = mat(0x1c1c1f, .55, .1), band = mat(0xff8a3c, .6, 0, { bumpMap: grain, bumpScale: .004 });
      mesh(lathe(smooth([[0, .27], [.25, .262], [.5, .2], [.64, .07], [.66, -.02]], 60)), alu, 0, 0, 0, g);
      mesh(lathe(smooth([[.66, -.02], [.62, -.12], [.45, -.21], [.2, -.235], [0, -.24]], 50)), base, 0, 0, 0, g); mesh(new T.TorusGeometry(.662, .009, 12, 120), mat(0xe6e8ec, .15, 1), 0, -.02, 0, g).rotation.x = Math.PI / 2;
      const s = new T.CatmullRomCurve3([[.63, -.03, .05], [.78, -.06, .16], [.8, -.12, .34], [.66, -.14, .46], [.52, -.07, .4]].map((p) => new T.Vector3(...p))); mesh(new T.TubeGeometry(s, 50, .018, 10), band, 0, 0, 0, g);
      return g;
    }
    function chair() {
      const g = new T.Group(), fab = mat(0x15948c, .85, 0, { bumpMap: grain, bumpScale: .006 }), leg = mat(0x2a1c14, .4, 0);
      const seat = mesh(rbox(.82, .74, .17, .12, .05), fab, 0, -.12, .06, g); seat.rotation.x = -Math.PI / 2 + .1;
      const back = mesh(rbox(.84, .82, .16, .2, .06), fab, 0, .27, -.33, g); back.rotation.x = -.26;
      [-1, 1].forEach((s) => { const a = mesh(rbox(.72, .34, .12, .13, .045), fab, s * .45, .03, .04, g); a.rotation.y = Math.PI / 2; [-1, 1].forEach((f) => { const l = mesh(new T.CylinderGeometry(.022, .014, .42, 20), leg, s * .34, -.4, f * .26 + .04, g); l.rotation.set(-f * .16, 0, s * .14); }); });
      return g;
    }
    function room() {
      const g = new T.Group(), wall = mat(0xd9d8d5, .9, 0), floor = mat(0xffffff, .55, 0, { map: wood }), fab = mat(0xd9502a, .9, 0), oak = mat(0x8a5d3b, .5, 0), rug = mat(0xf2a73c, 1, 0), dk = mat(0x222326, .5, .3), leaf = mat(0x2fa84f, .7, 0), glow = mat(0xffe2b0, .5, 0, { emissive: 0xffb866, emissiveIntensity: 1.6 });
      const b = (w, h, d, m, x, y, z, r) => mesh(rbox(w, h, d, r || .01, Math.min(.012, d / 4)), m, x, y, z, g);
      const w = 1.62, d = 1.26, h = .72, y0 = -.3;
      mesh(new T.BoxGeometry(w, .04, d), floor, 0, y0 - .02, 0, g);
      const wl = (len, holesA) => { const s = new T.Shape(); s.moveTo(-len / 2, 0); s.lineTo(len / 2, 0); s.lineTo(len / 2, h); s.lineTo(-len / 2, h); holesA.forEach(([a, c, e, f]) => { const p = new T.Path(); p.moveTo(a, c); p.lineTo(a, f); p.lineTo(e, f); p.lineTo(e, c); s.holes.push(p); }); return new T.ExtrudeGeometry(s, { depth: .04, bevelEnabled: false }); };
      mesh(wl(w + .04, [[-.1, .2, .62, .6]]), wall, 0, y0 - .04, -d / 2 - .04, g);
      const L = mesh(wl(d, [[-.5, .04, -.22, .56]]), wall, -w / 2 - .04, y0 - .04, 0, g); L.rotation.y = Math.PI / 2;
      b(.012, .4, .012, dk, .26, y0 + .36, -d / 2 - .02, .003);
      const rg = mesh(new T.BoxGeometry(.86, .012, .62), rug, .05, y0 + .008, .06, g);
      b(.74, .13, .3, fab, .18, y0 + .09, -.42, .05); b(.74, .24, .09, fab, .18, y0 + .2, -.55, .04); b(.08, .2, .3, fab, -.19, y0 + .12, -.42, .035); b(.08, .2, .3, fab, .55, y0 + .12, -.42, .035);
      mesh(new T.CylinderGeometry(.17, .17, .022, 64), oak, .12, y0 + .13, .04, g); [0, 1, 2].forEach((i) => mesh(new T.CylinderGeometry(.01, .008, .12, 12), dk, .12 + Math.cos(i * TAU / 3) * .11, y0 + .06, .04 + Math.sin(i * TAU / 3) * .11, g));
      b(.16, .13, .62, oak, -.7, y0 + .09, .28); b(.02, .26, .44, dk, -.76, y0 + .32, .28, .008);
      mesh(new T.CylinderGeometry(.055, .055, .012, 32), dk, .68, y0 + .01, -.45, g); mesh(new T.CylinderGeometry(.007, .007, .5, 12), dk, .68, y0 + .25, -.45, g); mesh(new T.CylinderGeometry(.055, .09, .12, 40, 1, true), glow, .68, y0 + .53, -.45, g);
      mesh(new T.CylinderGeometry(.06, .045, .11, 32), wall, -.64, y0 + .055, -.48, g); for (let i = 0; i < 11; i++) { const l = mesh(new T.SphereGeometry(.07, 14, 10), leaf, -.64 + Math.cos(i * 2.4) * .06, y0 + .2 + (i % 4) * .045, -.48 + Math.sin(i * 2.4) * .06, g); l.scale.set(.42, 1.25, .16); l.rotation.set(.35 * Math.sin(i), i * 2.4, .5 * Math.cos(i * 1.7)); }
      const f = b(.3, .3, .3, fab, .55, y0 + .1, .34, .07); f.scale.set(1, .62, 1); f.rotation.y = .5;
      return g;
    }

    const world = new T.Group(); scene.add(world);
    const list = ['camera', 'carafe', 'speaker'];
    const objs = {}, HALF = { camera: .36, carafe: .69, speaker: .25, chair: .6, room: .36 };
    const P = { uCover: { value: 0 }, uScan: { value: 0 }, uBuild: { value: 0 }, uBuildAmt: { value: 0 }, uGap: { value: 0 }, uTime: { value: 0 }, uPx: { value: R.getPixelRatio() }, uPass: { value: 1 }, uDir: { value: 1 }, uSnap: { value: 0 }, uGone: { value: 0 }, uFine: { value: 0 } };
    function cloud(g, half, name) {
      g.updateMatrixWorld(true); const tris = [], cum = []; let sum = 0; const a = new T.Vector3(), b = new T.Vector3(), c = new T.Vector3();
      g.traverse((o) => { if (!o.isMesh) return; const p = o.geometry.attributes.position, ix = o.geometry.index, n = ix ? ix.count : p.count; for (let i = 0; i < n; i += 3) { const v = [0, 1, 2].map((k) => new T.Vector3().fromBufferAttribute(p, ix ? ix.getX(i + k) : i + k).applyMatrix4(o.matrixWorld)); b.subVectors(v[1], v[0]); c.subVectors(v[2], v[0]); a.crossVectors(b, c); const s = a.length() / 2; if (s < 1e-9) continue; sum += s; cum.push(sum); tris.push([v, a.clone().normalize(), o === g.children[0] ? 0 : 1]); } });
      const G = { camera: [[-.6, -.1, .15], [-.22, -.3, .17]], carafe: [[-.2, -.2, .4], [.24, -.48, .38]], speaker: [[-.32, .12, .42], [.2, .02, .6]] }[name];
      const N = 42000, NF = 28000, aS = new Float32Array(N * 2), ex = new Uint8Array(N), pos = new Float32Array(N * 3), nor = new Float32Array(N * 3), ran = new Float32Array(N * 3);
      for (let i = 0; i < N; i++) { const r = rnd() * sum; let lo = 0, hi = cum.length - 1; while (lo < hi) { const m = lo + hi >> 1; cum[m] < r ? lo = m + 1 : hi = m; } const [v, n, extra] = tris[lo]; ex[i] = extra; let u = rnd(), w = rnd(); if (u + w > 1) { u = 1 - u; w = 1 - w; } a.copy(v[0]).multiplyScalar(1 - u - w).addScaledVector(v[1], u).addScaledVector(v[2], w); if (name === 'carafe' && Math.hypot(a.x - .166, a.y - .67, a.z - .212) < .19) { i--; continue; } if (n.dot(a) < 0) n.negate(); a.toArray(pos, i * 3); n.toArray(nor, i * 3); ran[i * 3] = rnd(); ran[i * 3 + 1] = rnd(); ran[i * 3 + 2] = rnd(); }
      const q = new T.BufferGeometry(); q.setAttribute('position', new T.BufferAttribute(pos, 3)); q.setAttribute('aN', new T.BufferAttribute(nor, 3)); q.setAttribute('aR', new T.BufferAttribute(ran, 3)); q.setAttribute('aS', new T.BufferAttribute(aS, 2)); q.setAttribute('aF', new T.BufferAttribute(Float32Array.from({ length: N }, (_, i) => i < 13000 ? 0 : i < NF ? .5 : 1), 1)); q.userData = { N, NF, ex, pos, nor, aS, reach: null };
      const m = new T.ShaderMaterial({ transparent: true, depthWrite: false, blending: T.AdditiveBlending, uniforms: Object.assign({ uHalf: { value: half }, uG1: { value: new T.Vector3(...G[0]) }, uG2: { value: new T.Vector3(...G[1]) } }, P),
        vertexShader: spectrum + `attribute vec3 aN,aR;attribute vec2 aS;attribute float aF;uniform float uCover,uScan,uBuild,uBuildAmt,uGap,uTime,uPx,uHalf,uPass,uDir,uSnap,uGone,uFine;uniform vec3 uG1,uG2;varying vec3 vC;varying float vA;
        void main(){vec3 p=position;float al=0.;float seen=step(.5,aS.x);float e=1.-pow(1.-clamp((uTime-aS.y)/.35,0.,1.),3.);float hy=(p.y+uHalf)/(2.*uHalf);float sa=seen*e*.95;
        float t=clamp((uBuild*1.45-hy*.95-aR.z*.12)/.34,0.,1.);float te=t*t*(3.-2.*t);
        float th=aR.x*6.28318+uTime*(.25+aR.y*.35)+(1.-te)*2.;float rad=.55+aR.y*.75;vec3 cl=vec3(cos(th)*rad,(aR.z-.5)*1.9+sin(uTime*.8+aR.x*9.)*.06,sin(th)*rad);
        vec3 bp=mix(mix(cl,p+(cl-p)*.34+aN*.08,te),p,uSnap);float ba=mix(.75,1.,te)*(1.-smoothstep(.5,1.,uGone))*step(aF,.25);
        float g1=step(aS.x,-.5)*step(aF,.75);float ga=g1*uGap*(.6+.4*sin(uTime*3.+aR.x*2.));
        p=mix(p,bp,uBuildAmt);al=max(max(sa*uScan,ba*uBuildAmt),ga);
        vec4 mv=modelViewMatrix*vec4(p+aN*.006,1.);gl_Position=projectionMatrix*mv;gl_PointSize=uPx*(1.3+aR.y*1.5)*(9./-mv.z)*(1.+1.3*uGap*step(.01,ga)*(1.-uScan)+.9*uBuildAmt+.1*uScan)*mix(1.,(1.+1.4*(1.-e))*(1.-.3*step(.75,aF)),uScan);
        vec3 got=mix(mix(vec3(1.,.72,.16),vec3(.12,1.,.72),step(2.5,aS.x)),vec3(1.),1.-e);vC=mix(mix(1.25*spec((-mv.z+(modelViewMatrix*vec4(0.,0.,0.,1.)).z+.62)/.8),got,uScan*(1.-uBuildAmt)),vec3(1.,.71,.15),step(.01,ga)*uGap);vA=al;}`,
        fragmentShader: 'varying vec3 vC;varying float vA;void main(){float d=length(gl_PointCoord-.5);if(vA<.01||d>.5)discard;gl_FragColor=vec4(vC,vA*smoothstep(.5,.15,d));}' });
      const pts = new T.Points(q, m); pts.frustumCulled = false; return pts;
    }
    const clip = new T.Plane(new T.Vector3(0, 1, 0), 99);
    Object.entries({ camera, carafe, speaker, chair, room }).forEach(([k, f]) => {
      own = { uFade: { value: 1 }, uHot: { value: 0 }, uChip: { value: new T.Vector4(0, 0, 0, 0) }, uLoc: { value: new T.Matrix4() }, uMend: { value: 0 }, uMark: { value: 0 } }; if (k === 'carafe') own.uChip.value.set(.166, .67, .212, .17); const mine = own; const holder = new T.Group(), g = f(); const pts = list.includes(k) ? cloud(g, HALF[k], k) : null;
      g.traverse((o) => { if (o.isMesh) { o.userData.m = o.material; if (list.includes(k)) o.material.clippingPlanes = [clip]; } });
      holder.add(g); if (pts) holder.add(pts); world.add(holder); objs[k] = { holder, g, pts, s: 0, x: 0, z: 0, yaw: 0, own: mine, fade: 1 };
    });
    /* What has the camera really seen? From each side, draw the object's depth, then keep only the dots that face the camera with nothing in front. */
    const BINS = 40, bins = new Uint8Array(BINS), dRT = new T.WebGLRenderTarget(192, 192), dBuf = new Uint8Array(192 * 192 * 4), dCam = new T.PerspectiveCamera(14, 1, 1, 10), dScene = new T.Scene(), dObj = {}, vp = new T.Matrix4(), seenAt = new T.Vector3(), upAt = new T.Vector3(), spinM = new T.Matrix4(), bitM = new T.Matrix4(), snap = {};
    dScene.overrideMaterial = new T.MeshDepthMaterial({ depthPacking: T.RGBADepthPacking, side: T.DoubleSide }); list.forEach((k) => { dObj[k] = objs[k].g.clone(true); dObj[k].visible = false; dScene.add(dObj[k]); });
    let walk = 0; const turnAt = () => ((walk % 1) + 1) % 1;
    function look(k, pos, up, each) {
      const u = objs[k].pts.geometry.userData, L = Math.max(1.6, pos.length()); dCam.position.copy(pos); dCam.up.copy(up); dCam.fov = 2 * Math.asin(1.03 / L) * 180 / Math.PI; dCam.near = L - 1.1; dCam.far = L + 1.1; dCam.updateProjectionMatrix(); dCam.lookAt(0, 0, 0); dCam.updateMatrixWorld(true);
      list.forEach((n) => { dObj[n].visible = n === k; }); R.setRenderTarget(dRT); R.setClearColor(0xffffff, 1); R.clear(); R.render(dScene, dCam); R.readRenderTargetPixels(dRT, 0, 0, 192, 192, dBuf); R.setRenderTarget(null); R.setClearColor(0, 0);
      const m = vp.multiplyMatrices(dCam.projectionMatrix, dCam.matrixWorldInverse).elements, p = u.pos, n = u.nor;
      for (let i = 0; i < u.N; i++) { const a = i * 3, x = p[a], y = p[a + 1], z = p[a + 2], dx = pos.x - x, dy = pos.y - y, dz = pos.z - z; const f = Math.abs(dx * n[a] + dy * n[a + 1] + dz * n[a + 2]) / Math.hypot(dx, dy, dz); if (f < .25) continue;
        const w = m[3] * x + m[7] * y + m[11] * z + m[15], X = ((m[0] * x + m[4] * y + m[8] * z + m[12]) / w * .5 + .5) * 192 | 0, Y = ((m[1] * x + m[5] * y + m[9] * z + m[13]) / w * .5 + .5) * 192 | 0; if (X < 0 || Y < 0 || X > 191 || Y > 191) continue; const q = (Y * 192 + X) * 4;
        const d = (dBuf[q] / 16777216 + dBuf[q + 1] / 65536 + dBuf[q + 2] / 256 + dBuf[q + 3]) / 256; if ((m[2] * x + m[6] * y + m[10] * z + m[14]) / w * .5 + .5 <= d + (.005 + .009 * Math.sqrt(1 - f * f) / f) / 2.2) each(i, u); }
    }
    /* where the phone stands for one side of one round, seen from the object */
    function stand(b, pass, noflip) { const low = pass > 1 && noflip; spinM.makeRotationX(pass > 1 && !noflip ? -Math.PI : 0).multiply(bitM.makeRotationY(-(b + .5) / BINS * TAU)).multiply(bitM.makeRotationX(low ? -.2 : -.52)); seenAt.set(0, 0, pass > 2 ? 6.8 : 8.6).applyMatrix4(spinM); upAt.set(0, 1, 0).applyMatrix4(spinM); }
    function reach(k) { const u = objs[k].pts.geometry.userData; if (u.reach) return u; u.reach = new Uint8Array(u.N); for (let i = 0; i < 32; i++) { stand((i % 16) * 2.5, i < 16 ? 1 : 2, false); look(k, seenAt, upAt, (j) => { u.reach[j] = 1; }); } for (let i = 0; i < u.NF; i++) if (u.reach[i] && !u.aS[i * 2]) u.aS[i * 2] = -1; objs[k].pts.geometry.attributes.aS.needsUpdate = true; return u; }
    function take(k, close, when) { if (!objs[k].pts.geometry.userData.reach) { const a = seenAt.clone(), b = upAt.clone(); reach(k); seenAt.copy(a); upAt.copy(b); } look(k, seenAt, upAt, (i, u) => { if ((i >= u.NF && !close) || (S.part && u.ex[i])) return; if (u.aS[i * 2] <= 0) { u.aS[i * 2] = 1; u.aS[i * 2 + 1] = when; } else u.aS[i * 2]++; }); objs[k].pts.geometry.attributes.aS.needsUpdate = true; }
    /* share of the surface that has dots, counted, not timed */
    function share(k) { const u = reach(k); let a = 0, n = 0; for (let i = 0; i < u.NF; i++) if (u.reach[i] && !(S.part && u.ex[i])) { n++; if (u.aS[i * 2] > 2) a++; } return n ? a / n : 0; }
    /* each saved scan keeps its own views. In the demo, the first scan rushed past the back, so that side is weak. */
    const kept = {}, older = {};
    function put(k, a) { const g = objs[k].pts.geometry; g.userData.aS.set(a); g.attributes.aS.needsUpdate = true; }
    function load(k) { reach(k); if (!kept[k]) { wipe(); [1, 2].forEach((p) => { for (let b = 0; b < BINS; b += 2) { const q = p > 1 ? (59 - b) % BINS : b; if (q > 10 && q < 34 && b !== 22) continue; stand(b, p, false); take(k, false, -9); } }); kept[k] = objs[k].pts.geometry.userData.aS.slice(); } else put(k, kept[k]); return share(k); }
    function ticks() { const a = ring.geometry.attributes.aOn; for (let i = 0; i < a.count; i++) a.array[i] = bins[(i / 6 | 0) / 3 | 0]; a.needsUpdate = true; }
    function wipe() { list.forEach((k) => { const u = objs[k].pts.geometry.userData; for (let i = 0; i < u.N; i++) { u.aS[i * 2] = u.reach && i < u.NF && u.reach[i] ? -1 : 0; u.aS[i * 2 + 1] = -9; } objs[k].pts.geometry.attributes.aS.needsUpdate = true; }); }
    /* alternate finishes */
    const fin = own = { uFade: { value: 1 }, uHot: { value: 0 }, uChip: { value: new T.Vector4(0, 0, 0, 0) }, uLoc: { value: new T.Matrix4() }, uMend: { value: 0 }, uMark: { value: 0 } };
    const clay = beamed(new T.MeshPhysicalMaterial({ color: 0xc9c7c3, roughness: .78, clippingPlanes: [clip] }));
    const wire = beamed(new T.MeshBasicMaterial({ color: 0xdfe6ee, wireframe: true, transparent: true, opacity: .2, clippingPlanes: [clip] }));
    const ice = beamed(new T.MeshPhysicalMaterial({ color: 0xdcecff, roughness: .03, metalness: .1, transparent: true, opacity: .3, envMapIntensity: 3.4, depthWrite: false, clippingPlanes: [clip] }));
    let finish = 'colour';
    const setFinish = (f) => { if (f === finish) return; finish = f; list.forEach((k) => objs[k].g.traverse((o) => { if (o.isMesh) o.material = { clay, wireframe: wire, glass: ice }[f] || o.userData.m; })); };

    const inr = new T.Group(), eye = new T.Vector3(.34, .13, .3), T0 = -1.55, K = 3.6, edgeMat = new T.MeshBasicMaterial({ color: 0xffffff, transparent: true, depthTest: false, depthWrite: false, fog: false, toneMapped: false }), edges = []; objs.room.g.add(inr);
    const when = (x, z) => { const f = Math.atan2(x - eye.x, -(z - eye.z)) - T0 - .12, u = ((f % TAU + TAU) % TAU) / TAU; return u > .97 ? 0 : u; };
    const edge = (a, b, t0, t1) => { const A = new T.Vector3(...a), B = new T.Vector3(...b), L = A.distanceTo(B), m = new T.Mesh(new T.BoxGeometry(.0036, .0036, 1).translate(0, 0, .5), edgeMat); m.position.copy(A); m.up.set(0, 1, .001); m.lookAt(B); m.renderOrder = 9; inr.add(m); edges.push({ m, L, t0, t1 }); };
    let WT = []; { const X = .81, Z = .63, b = -.3, t = .38, C = [[-X, Z], [-X, -Z], [X, -Z], [X, Z], [-X, Z]], tt = [0, when(-X, -Z), when(X, -Z), when(X, Z), when(-X, Z)]; WT = tt; for (let i = 0; i < 4; i++) { [b, t].forEach((y) => edge([C[i][0], y, C[i][1]], [C[i + 1][0], y, C[i + 1][1]], tt[i], tt[i + 1])); edge([C[i + 1][0], b, C[i + 1][1]], [C[i + 1][0], t, C[i + 1][1]], tt[i + 1] - .02, tt[i + 1] + .03); }
      const wm = mat(0xd9d8d5, .9, 0); mesh(new T.BoxGeometry(.04, .72, 1.3), wm, X + .02, .02, 0, inr); mesh(new T.BoxGeometry(1.7, .72, .04), wm, 0, .02, Z + .02, inr); mesh(new T.BoxGeometry(1.7, .03, 1.34), mat(0x8d9094, .95, 0), 0, .395, 0, inr);
      const dk = mat(0x24272b, .5, .2), oak = mat(0x8a5d3b, .6, 0); mesh(new T.BoxGeometry(.02, .24, .34), dk, X - .01, .12, -.12, inr); mesh(new T.BoxGeometry(.022, .19, .29), mat(0xaab4bd, .8, 0), X - .012, .12, -.12, inr); mesh(new T.BoxGeometry(.27, .6, .02), oak, .1, 0, Z - .01, inr); mesh(new T.SphereGeometry(.012, 16, 12), dk, .2, -.02, Z - .03, inr); }
    const FOUND = [['TV', -.76, .02, .28, .04, .26, .44], ['Table', .12, -.2, .04, .35, .17, .35], ['Sofa', .18, -.13, -.44, .82, .33, .34], ['Window', .26, .06, -.64, .72, .4, .02], ['Chair', .55, -.2, .34, .34, .2, .34], ['Door', .1, 0, .61, .27, .6, .02]].map(([name, x, y, z, w, h, d]) => { const at = Math.max(.03, when(x, z)), c = (i, j, k) => [x + i * w / 2, y + j * h / 2, z + k * d / 2]; [[-1, -1], [-1, 1], [1, -1], [1, 1]].forEach(([p, q]) => { edge(c(-1, p, q), c(1, p, q), at, at + .03); edge(c(p, -1, q), c(p, 1, q), at + .01, at + .04); if (d > .03) edge(c(p, q, -1), c(p, q, 1), at + .01, at + .04); }); return { name, at: at + .005, p: new T.Vector3(x, y + h / 2 + .02, z) }; });
    let rc = 0, snapT = 0, ft = 0, warp = false;

    /* contact shadow, table, blurred room behind the table, orbit ring */
    own = { uFade: { value: 1 }, uHot: { value: .12 }, uChip: { value: new T.Vector4(0, 0, 0, 0) }, uLoc: { value: new T.Matrix4() }, uMend: { value: 0 }, uMark: { value: 0 } };
    const blob = new T.Mesh(new T.PlaneGeometry(1, 1), new T.MeshBasicMaterial({ transparent: true, depthWrite: false, toneMapped: false, map: tex(128, 128, (g) => { const r = g.createRadialGradient(64, 64, 4, 64, 64, 63); r.addColorStop(0, 'rgba(0,0,0,.85)'); r.addColorStop(.5, 'rgba(0,0,0,.35)'); r.addColorStop(1, 'rgba(0,0,0,0)'); g.fillStyle = r; g.fillRect(0, 0, 128, 128); }) })); blob.rotation.x = -Math.PI / 2; world.add(blob);
    const table = new T.Mesh(new T.PlaneGeometry(9, 8.2), new T.MeshPhysicalMaterial({ map: wood, roughness: .42, clearcoat: .25, clearcoatRoughness: .4, transparent: true, envMapIntensity: .45 })); table.rotation.x = -Math.PI / 2; table.receiveShadow = true; table.geometry.translate(0, -.9, 0); world.add(table);
    const bk = new T.Mesh(new T.PlaneGeometry(12, 9), new T.MeshBasicMaterial({ transparent: true, depthWrite: false, fog: false, toneMapped: false, map: tex(512, 384, (g, w, h) => { const l = g.createLinearGradient(0, 0, 0, h); l.addColorStop(0, '#1b191b'); l.addColorStop(.42, '#4a403b'); l.addColorStop(1, '#4a403b'); g.fillStyle = l; g.fillRect(0, 0, w, h); const o = (x, y, r, c, a) => { const q = g.createRadialGradient(x, y, 0, x, y, r); q.addColorStop(0, c + a + ')'); q.addColorStop(1, c + '0)'); g.fillStyle = q; g.fillRect(0, 0, w, h); }; o(205, 100, 60, 'rgba(255,196,128,', '.55'); o(300, 80, 80, 'rgba(178,196,220,', '.22'); o(330, 120, 40, 'rgba(255,170,96,', '.3'); o(110, 220, 80, 'rgba(70,92,74,', '.6'); }) })); beamed(bk.material); beamed(table.material); bk.position.set(0, 1.4, -5); scene.add(bk); bk.renderOrder = -5; table.renderOrder = -4;
    const ringG = new T.BufferGeometry(), rp = [], ra = []; for (let i = 0; i < 120; i++) { const big = i % 10 === 0, a = (i + .34) / 120, b = (i + .66) / 120, pt = (r, t) => { const th = t * TAU + Math.PI / 2; return [Math.cos(th) * r, 0, Math.sin(th) * r]; }; [[1.0, a], [big ? 1.12 : 1.06, a], [big ? 1.12 : 1.06, b], [1.0, a], [big ? 1.12 : 1.06, b], [1.0, b]].forEach(([r, t]) => { rp.push(...pt(r, t)); ra.push((i + .5) / 120); }); }
    ringG.setAttribute('position', new T.Float32BufferAttribute(rp, 3)); ringG.setAttribute('aT', new T.Float32BufferAttribute(ra, 1));
    const ring = new T.Mesh(ringG.setAttribute('aOn', new T.Float32BufferAttribute(new Float32Array(ra.length), 1)), new T.ShaderMaterial({ transparent: true, side: T.DoubleSide, depthWrite: false, uniforms: Object.assign({ uWalk: { value: 0 }, uLive: { value: 0 }, uA: { value: 0 }, uGo: { value: 0 } }, P), vertexShader: spectrum + 'attribute float aT,aOn;uniform float uWalk,uLive,uTime,uGo;varying vec4 vC;void main(){float f=aOn;float w=abs(fract(aT-uWalk+.5)-.5);float n=smoothstep(.05,0.,w)*uLive;vC=vec4(mix(vec3(1.),vec3(.12,1.,.72),f),mix(.34,1.,f));vC.rgb=mix(vC.rgb,vec3(.7,1.,.9),n);float q=fract(uTime*.55)*.16;float go=smoothstep(.022,0.,abs(fract(aT-uWalk-q+.5)-.5))*(1.-q/.16)*uGo;vC.rgb=mix(vC.rgb,vec3(.5,.92,1.),go);vC.a=max(vC.a,go);vec3 p=position;p.y+=n*.03+go*.02;gl_Position=projectionMatrix*modelViewMatrix*vec4(p,1.);}', fragmentShader: 'varying vec4 vC;uniform float uA;void main(){gl_FragColor=vec4(vC.rgb,vC.a*uA);}' })); world.add(ring);

    /* measuring lines */
    const EXT = { camera: [.69, .39, .2], carafe: [.47, .69, .47], speaker: [.66, .25, .66] }, MK = {}, lineMat = new T.LineBasicMaterial({ color: 0xffffff, vertexColors: true, transparent: true, opacity: 0, toneMapped: false, fog: false });
    list.forEach((k) => { const [x, y, z] = EXT[k], g = .13, m = MK[k] = [[-x, -y - g, z, x, -y - g, z], [-x - g, -y, z * .5, -x - g, y, z * .5], [x + g, -y, -z, x + g, -y, z]], q = []; m.forEach((l, i) => { q.push(...l); [0, 3].forEach((o) => { const a = l.slice(o, o + 3), b = a.slice(), ax = i === 1 ? 0 : 1; a[ax] -= .035; b[ax] += .035; q.push(...a, ...b); }); }); const lg = new T.BufferGeometry(); lg.setAttribute('position', new T.Float32BufferAttribute(q, 3)); lg.setAttribute('color', new T.Float32BufferAttribute([0xff8b7a, 0x5fe3a1, 0x56dde8].flatMap((h) => { const c = new T.Color(h); return Array(6).fill([c.r, c.g, c.b]).flat(); }), 3)); objs[k].lines = new T.LineSegments(lg, lineMat); objs[k].holder.add(objs[k].lines); });

    const marks = new T.Group(), mk = [], dotG = new T.SphereGeometry(.017, 20, 14), dotM = new T.MeshBasicMaterial({ color: 0xffffff, depthTest: false, transparent: true, toneMapped: false, fog: false }), tape = new T.Line(new T.BufferGeometry().setAttribute('position', new T.Float32BufferAttribute([0, 0, 0, 0, 0, 0], 3)), dotM); tape.frustumCulled = false; marks.add(tape, new T.Mesh(dotG, dotM), new T.Mesh(dotG, dotM)); marks.children.forEach((m) => { m.renderOrder = 20; }); const ray = new T.Raycaster(), hit = (x, y) => { const g = objs[shown()].g; g.updateWorldMatrix(true, true); ray.setFromCamera(new T.Vector2(x / W * 2 - 1, 1 - y / H * 2), cam); return ray.intersectObject(g, true).filter((h) => h.object.isMesh)[0]; };
    const grid = new T.Mesh(new T.PlaneGeometry(6, 6), new T.ShaderMaterial({ transparent: true, depthWrite: false, side: T.DoubleSide, uniforms: { uS: { value: .1 }, uA: { value: 0 }, uT: { value: tint }, uT2: { value: tint2 } }, vertexShader: 'varying vec2 vP;varying float vD,vX;void main(){vP=position.xy;vec4 mv=modelViewMatrix*vec4(position,1.);vD=-mv.z;vX=mv.x;gl_Position=projectionMatrix*mv;}', fragmentShader: 'varying vec2 vP;uniform float uS,uA;uniform vec3 uT,uT2;varying float vD,vX;' + spectrum + 'float ln(vec2 p,float w){vec2 f=abs(fract(p-.5)-.5)/fwidth(p);return 1.-min(min(f.x,f.y)/w,1.);}void main(){float r=length(vP);float a=(ln(vP/uS,1.)*.16+ln(vP/uS/5.,1.2)*.34)*smoothstep(2.5,.3,r);float pool=pow(smoothstep(1.35,.1,r),2.)*.34;vec3 lc=mix(uT,uT2,smoothstep(-.9,.9,vX));gl_FragColor=vec4(mix(lc,spec((vD-7.9)/2.6),a/(a+pool+.001)),(a*1.5+pool*(1.-a))*uA);}', extensions: { derivatives: true } })); grid.rotation.x = -Math.PI / 2; grid.renderOrder = -3; world.add(grid);
    const CM = { camera: .1, carafe: .0575, speaker: .0993 };
    const pr = R.getPixelRatio(), rt = new T.WebGLRenderTarget(W * pr, H * pr), white = new T.MeshBasicMaterial({ color: 0xffffff, side: T.DoubleSide, fog: false, toneMapped: false });
    const oScene = new T.Scene(), oCam = new T.OrthographicCamera(-1, 1, 1, -1, 0, 1), O = { tM: { value: rt.texture }, uRes: { value: new T.Vector2(W * pr, H * pr) }, uC: { value: new T.Vector2() }, uT: { value: 0 }, uA: { value: 0 }, uFl: { value: 0 }, uW: { value: 0 }, uPr: { value: pr }, uTime: P.uTime };
    oScene.add(new T.Mesh(new T.PlaneGeometry(2, 2), new T.ShaderMaterial({ transparent: true, depthTest: false, depthWrite: false, uniforms: O, vertexShader: 'varying vec2 vU;void main(){vU=uv;gl_Position=vec4(position.xy,0.,1.);}', fragmentShader: `varying vec2 vU;uniform sampler2D tM;uniform vec2 uRes,uC;uniform float uT,uA,uFl,uW,uPr,uTime;
      float mx(float r){float m=0.;for(int i=0;i<12;i++){float a=float(i)*.5236;m=max(m,texture2D(tM,vU+vec2(cos(a),sin(a))*r*uPr/uRes).r);}return m;}
      void main(){float m=texture2D(tM,vU).r;float e=mx(2.1)*(1.-m);float g=(mx(4.)+mx(7.)+mx(11.))/3.*(1.-m);vec2 d=(vU-uC)*uRes;float a=fract(atan(d.x,d.y)/6.28318+.5);a=min(a,1.-a)*2.;
      float on=smoothstep(uT+.002,uT-.002,a);float hd=(1.-step(1.,uT))*smoothstep(.07,0.,abs(a-uT));float ds=mix(1.,step(fract(a*44.-uTime*.6),.55),uW);
      vec3 c=mix(vec3(.12,1.,.72),vec3(1.,.72,.16),uW);float al=(e+g*.26)*on*ds+hd*(e+g*.9)+m*uFl*.22;if(uFl>.02){float w=(1.-uFl)*34.;al+=max(0.,mx(w+5.)-mx(w))*uFl*.9;}gl_FragColor=vec4(mix(c,vec3(1.),hd*.8+uFl*.4),clamp(al,0.,1.)*uA);}` })));
    const fogMono = new T.Color().setRGB(.006, .007, .008); let wasPart = false, trace = 0, traced = '', flash = 0, slowNow = false;

    /* ---- state and motion ---- */
    const S = { screen: 'launch', idx: 0, choice: 'camera', tool: 'light', plan: false, light: [.74, .24], crop: 0, running: false, limit: .92, part: false, fix: false, two: false, k: 1, mended: false, enh: false, sel: true, hidden: [], pass: 1, noflip: false, gap: false, rrun: false, off: false, big: false };
    const cur = { sel: 1, y: 0, pitch: .1, scale: 1, table: 0, ring: 0, scan: 0, build: 0, gap: 0, dim: 1, lines: 0, grid: 0, mono: 0, warn: 0, ox: 0, oz: 0, car: 0, crop: 0, mend: 0, mark: 0, lx: .74, ly: .24, blob: 1, labels: 0, flip: 0, inn: 0, cap: 0, tw: -.62 }, vel = {};
    let yaw = .5, yv = 0, pd = 0, drag = null, last = 0, beam = -1.6, raf = 0, dead = false, lastScreen = '', px = 0, py = 0;
    function target() {
      const s = S.screen, t = { y: s === 'library' ? .62 : .3, pitch: .16, scale: 1.18, table: 0, ring: 0, scan: 0, build: 0, gap: 0, dim: 1, lines: 0, car: S.idx + 3 * Math.round((cur.car - S.idx) / 3), blob: .75, crop: 0, grid: 1, mono: 0, inn: 0, cap: 0 }; const two = S.pass > 1;
      if (s === 'launch') Object.assign(t, { y: .42, scale: 1.2, dim: .05, blob: 0, grid: 0 });
      if (s === 'tips') Object.assign(t, { y: 1.12, scale: .8, pitch: .2, grid: 0 });
      if (s === 'choose') Object.assign(t, { y: .72, scale: S.choice === 'room' ? .92 : .98, pitch: S.choice === 'room' ? .5 : .2, grid: 0 });
      if (s === 'scan') Object.assign(t, { y: -.02, scale: 1.04, pitch: .52, table: 1, ring: 1, scan: 1, blob: 0, grid: 0, mono: 1, pitch: two && S.noflip ? .2 : .52, cap: two || P.uCover.value > 0 ? 1 : 0, lines: trace >= 1 && S.sel && !S.part && !S.fix ? 1 : 0 }, S.pass > 2 ? { scale: (S.big ? 1.12 : 1.32) * (S.idx === 1 ? .84 : 1), y: S.big ? .3 : S.idx === 1 ? -.1 : .06 } : S.big ? { scale: .88, y: .36 } : null);
      if (s === 'scan' && S.off) Object.assign(t, { y: .55, scale: 1.1, pitch: .16, table: 0, ring: 0, scan: 0, mono: 0, dim: .13, cap: 0 });
      if (s === 'flip') Object.assign(t, { y: .12, scale: 1.04, pitch: S.noflip ? .2 : .42, table: 1, scan: 1, blob: 0, grid: 0, mono: 1, cap: 1 });
      if (s === 'rscan') Object.assign(t, { y: 0, pitch: .1, blob: 0, grid: 0, mono: 1, inn: 1 });
      if (s === 'rdone') Object.assign(t, { y: .5, scale: .96, pitch: .6, grid: 0 });
      if (s === 'review') Object.assign(t, { y: .5, scale: 1.16, gap: S.gap ? 1 : 0 }, S.gap ? { pitch: -.5, grid: 0, blob: 0 } : null);
      if (s === 'build') { const sized = snapT > 2.5; Object.assign(t, { y: sized ? .46 : .38, scale: sized ? .98 : 1.08, build: 1, blob: 0, grid: .8, lines: sized ? 1 : 0 }); }
      if (s === 'enhance') Object.assign(t, { y: S.big ? .62 : .44, scale: S.big ? .92 : 1.1, pitch: .3, scan: 1, cap: 1, gap: 1 });
      if (s === 'studio') Object.assign(t, { y: .22, scale: S.tool === 'measure' ? .94 : 1.24, lines: S.tool === 'measure' && !S.two ? 1 : 0, crop: S.tool === 'crop' ? S.crop : S.crop });
      if (s === 'export') Object.assign(t, { y: 1.12, scale: .92 });
      if (s === 'room') Object.assign(t, { y: -.12, scale: .86, pitch: .46, table: 1, blob: 0, grid: 0 });
      if (s === 'spaces') Object.assign(t, { y: .34, scale: S.plan ? .98 : .96, pitch: S.plan ? Math.PI / 2 : .6, grid: 0 });
      if (S.big && (['spaces', 'rdone', 'tips', 'choose', 'review', 'build'].includes(s) || S.off)) { t.y += s === 'tips' ? .22 : .34; t.scale *= s === 'tips' ? .8 : .84; }
      return t;
    }
    const spring = (k, to, dt, w) => { glide(cur, k, to, dt, w, vel); };
    /* critically damped: starts soft, never overshoots, keeps its speed when the target changes */
    function glide(o, k, to, dt, w, vs) { vs = vs || (o.v || (o.v = {})); if (calm && calm.matches) { o[k] = to; vs[k] = 0; return; } const x = o[k] - to, v = vs[k] || 0, e = Math.exp(-w * dt), q = (v + w * x) * dt; vs[k] = (v - w * q) * e; o[k] = to + (x + q) * e; }
    const lamp = { x: 2.6, y: 4, z: 4.2, i: 2.2 }, turnv = {}; let since = 0, hid = false, shade = true; const wrap = (a) => ((a + Math.PI) % TAU + TAU) % TAU - Math.PI, ease = (to, dt, w) => { const o = { yaw }; glide(o, 'yaw', to, dt, w, turnv); yaw = o.yaw; };
    const v3 = new T.Vector3(), nrm = new T.Vector3();
    function shown() { return S.screen === 'choose' ? S.choice : ['spaces', 'rscan', 'rdone'].includes(S.screen) ? 'room' : ['library', 'studio', 'export', 'room', 'scan', 'flip', 'review', 'build', 'enhance'].includes(S.screen) ? list[S.idx] : 'camera'; }
    const mono_ = (s) => s === 'scan' || s === 'flip';
    const lines_ = (k) => objs[k] && objs[k].lines;
    function step(dt, now) {
      const t = target(), s = S.screen, w = 8; since += dt; cur.sel += ((S.sel ? 1 : 0) - cur.sel) * Math.min(1, dt * 7); if (s === 'library' && S.hidden.length >= list.length) t.blob = 0;
      if (warp) { warp = false; Object.keys(t).forEach((k) => { cur[k] = t[k]; vel[k] = 0; }); const a = shown(); Object.entries(objs).forEach(([k, o]) => { o.s = k === a ? 1 : 0; o.x = o.z = 0; o.v = {}; o.mode = ''; }); since = 0; yaw = a === 'room' ? 0 : -.42; yv = 0; lastScreen = s; }
      if (s !== lastScreen) { since = 0; if (s === 'spaces' && objs.room.s < .95) yaw = 0; if (s === 'launch') beam = -1.6; if (['library', 'review', 'studio', 'choose', 'export'].includes(s) && lastScreen) { yaw = ((yaw + Math.PI) % TAU + TAU) % TAU - Math.PI; } pd = 0; if (s === 'room') { cur.ox = 0; cur.oz = 0; } lastScreen = s; }
      ['y', 'pitch', 'scale', 'table', 'ring', 'scan', 'gap', 'dim', 'lines', 'blob', 'crop', 'grid', 'cap'].forEach((k) => spring(k, t[k], dt, w)); spring('mono', t.mono, dt, t.mono ? 22 : 5); spring('lx', S.light[0], dt, 22); spring('ly', S.light[1], dt, 22);
      if (!(drag && s === 'library')) spring('car', t.car, dt, 8); spring('tw', S.plan ? 0 : -.62, dt, 8); spring('inn', t.inn, dt, 4.5);
      /* step into or out of the room with a crossfade, never through a wall */
      if (dt && t.inn && cur.inn > .1 && cur.inn < .9) { if (cb.cut) cb.cut(620, 1.35); cur.inn = 1; vel.inn = 0; } else if (dt && !t.inn && cur.inn > .1) { if (cb.cut) cb.cut(560, .8); cur.inn = 0; vel.inn = 0; }
      const still = calm && calm.matches;
      if (s === 'flip' && !S.noflip) { ft += dt; const n = Math.floor(ft / 3), u = clamp((ft - n * 3 - .8) / 1.4, 0, 1); cur.flip = still ? .6 : (n + u * u * (3 - 2 * u)) * Math.PI; vel.flip = 0; }
      else { const to = s === 'scan' && S.pass > 1 && !S.noflip && !S.enh ? Math.PI : 0; if (ft) { ft = 0; cur.flip %= TAU; if (!to && cur.flip > Math.PI + .01) cur.flip -= TAU; } spring('flip', to, dt, 7); }
      cur.build += (t.build - cur.build) * (t.build ? Math.min(1, dt * 9) : 1);
      /* progress */
      if (s === 'scan' && S.running && !S.hold) { const c = P.uCover.value, k = shown(), b0 = Math.floor(turnAt() * BINS), slow = S.pass < 2 && c > .44 && c < .52; slowNow = slow; if (!drag && bins[b0]) walk += dt * .34; else if (!drag && Math.abs(wrap(walk * TAU - yaw)) < .3) walk += dt * (slow ? .03 : S.pass > 1 ? .15 : .11); const b = Math.floor(turnAt() * BINS); if (!bins[b] && Math.abs(wrap(walk * TAU - yaw)) < .3 && Math.abs(vel.flip || 0) < .2) { const h = objs[k].holder; h.updateWorldMatrix(true, false); bitM.copy(h.matrixWorld).invert(); seenAt.copy(cam.position).applyMatrix4(bitM); upAt.set(0, 1, 0).transformDirection(bitM); take(k, S.pass > 2, now); bins[b] = 1; ticks(); P.uCover.value = bins.reduce((a, v) => a + v, 0) / BINS; } cb.cover && cb.cover(P.uCover.value, slow, share(k)); if (P.uCover.value >= S.limit) { S.running = false; cb.scanned && cb.scanned(); } }
      if (s === 'build' && !S.hold && P.uBuild.value < 1) { P.uBuild.value = Math.min(1, P.uBuild.value + dt * .125); cb.build && cb.build(P.uBuild.value); }
      else if (s === 'build' && P.uBuild.value >= 1) { const was = snapT; snapT = still ? 9 : snapT + dt; if (was < .9 && snapT >= .9) cb.built && cb.built(); }
      if (s === 'rscan' && S.rrun && !S.hold && rc < 1) { rc = Math.min(1, rc + dt * .062); cb.room && cb.room(rc); }
      if (S.home && !drag) { const e = Math.exp(-dt * 7); cur.ox *= e; cur.oz *= e; yaw = -.42 + (yaw + .42) * e; if (Math.abs(cur.ox) + Math.abs(cur.oz) + Math.abs(yaw + .42) < .01) S.home = false; }
      /* yaw */
      if (s === 'scan') { const to = walk * TAU; ease(yaw + wrap(to - yaw), dt, 9); yv = 0; }
      else if (s === 'studio' && S.tool === 'measure' && S.two) { if (!drag) { yaw += yv * dt; yv *= Math.exp(-dt * 4); turnv.yaw = 0; } }
      else if (!drag) { yaw += yv * dt; yv *= Math.exp(-dt * 2.6); pd *= Math.exp(-dt * 3.5); const rest = { studio: S.tool === 'measure' ? .34 : null, spaces: S.plan ? 0 : null, rdone: 0, rscan: 0, enhance: .55 * TAU, review: .42, export: -.5 }[s]; if (rest !== undefined && rest !== null) ease(yaw + wrap(rest - yaw), dt, 7); else if (!(calm && calm.matches)) { if (s === 'build') { turnv.yaw = 0; const u = clamp((snapT - .55) / 2, 0, 1); yaw = -.42 - Math.pow(1 - P.uBuild.value, 2) * 4.2 + (TAU + .76) * u * u * (3 - 2 * u); } else if (s !== 'room' && s !== 'spaces' && Math.abs(yv) < .12) ease(Math.sin(now * .35) * .28 + (s === 'spaces' ? -.6 : -.42), dt, since < 1.8 ? 4.5 : 1.8); } }
      /* objects */
      if (s === 'build' && still) yaw = .34;
      const act = shown(), lib = s === 'library', bump = flash * (1 - flash) * .22, lift = Math.abs(Math.sin(cur.flip));
      const unit = (k) => k === 'carafe' ? .86 : k === 'room' ? .9 : 1;
      Object.entries(objs).forEach(([k, o]) => {
        let ts = k === act ? 1 : 0, tx = 0, tz = 0; const li = list.indexOf(k);
        if (lib && li >= 0) { let off = li - cur.car; off = ((off + 1.5) % 3 + 3) % 3 - 1.5; const a = Math.abs(off); ts = S.hidden.includes(li) ? 0 : 1 - Math.min(1, a) * .34; tx = off * 1.32; tz = -a * 1.5; o.x = tx; o.z = tz; glide(o, 's', ts, dt, 9); }
        else if (s === 'scan' && !S.off && li >= 0 && k !== act) { const first = list.filter((n) => n !== act)[0] === k; tx = first ? -.62 : .66; tz = first ? -1.75 : -1.5; glide(o, 'x', tx, dt, 8); glide(o, 'z', tz, dt, 8); glide(o, 's', .92, dt, 9); }
        else { glide(o, 'x', 0, dt, 8); glide(o, 'z', 0, dt, 8); glide(o, 's', ts, dt, ts ? 9 : 14); }
        const near = s === 'scan' && k !== act; if (near) o.fade += ((S.running || P.uCover.value > 0 ? 0 : 1) - o.fade) * Math.min(1, dt * 3.2); else if (k === act || o.s < .02) o.fade = 1; else if (lib) o.fade += (1 - o.fade) * Math.min(1, dt * 6); o.own.uFade.value = o.fade > .985 ? 1 : o.fade; o.own.uHot.value += ((k === act ? (s === 'rscan' ? -.12 : 1) : .1) - o.own.uHot.value) * Math.min(1, dt * 6);
        o.holder.visible = o.s > .015 && o.fade > .02; const sc = cur.scale * o.s * unit(k) * (k === act ? 1 + bump : 1); o.holder.scale.setScalar(Math.max(.001, sc));
        o.holder.position.set(o.x + (k === act ? cur.ox : 0), cur.table > .01 ? (HALF[k] * sc + (k === act ? lift * .42 + (k === 'camera' ? .07 : .02) * sc * (1 - Math.cos(cur.flip)) / 2 : 0)) * cur.table : 0, o.z + (k === act ? cur.oz : 0));
        const mode = near ? 'near' : lib ? 'lib' : k === act ? 'act' : 'out', face = near ? .5 : k === 'room' ? yaw + cur.tw : yaw - (lib ? o.x * .35 : 0); if (mode !== o.mode) { if (o.ry !== undefined && o.s > .03 && o.mode) { o.rb = wrap(o.ry - face); (o.v || (o.v = {})).rb = 0; } else o.rb = 0; o.mode = mode; } if (mode !== 'out') { glide(o, 'rb', 0, dt, 8); o.ry = face + o.rb; } o.holder.rotation.y = o.ry || 0; o.holder.rotation.order = 'YXZ'; o.holder.rotation.x = k === act ? cur.flip : 0;
      });
      world.position.set(0, cur.y, 0); world.rotation.set(cur.pitch + pd + py * .05, px * .06, 0);
      /* stand inside the room: put the visitor's eye at the camera and turn the room around it */
      const inn = clamp(cur.inn, 0, 1), fov = 28 + inn * 50; if (Math.abs(cam.fov - fov) > .01) { cam.fov = fov; cam.updateProjectionMatrix(); }
      inr.visible = inn > .02; if (shade !== inn < .5) { shade = inn < .5; [objs.room.holder, inr].forEach((g) => g.traverse((m) => { if (m.isMesh) { if (m.userData.cast === undefined) m.userData.cast = m.castShadow; m.castShadow = shade && m.userData.cast; } })); } inr.children.forEach((m) => { if (m.material !== edgeMat) m.visible = inn > .55; }); edgeMat.opacity = inn * .92;
      if (inn > .002) { const h = objs.room.holder, ry = T0 + rc * TAU * .97, k = h.scale.x + (K - h.scale.x) * inn; world.updateMatrixWorld(true); v3.copy(cam.position); world.worldToLocal(v3); nrm.copy(eye).multiplyScalar(K).applyAxisAngle(new T.Vector3(0, 1, 0), ry); v3.sub(nrm); h.position.lerp(v3, inn); h.scale.setScalar(k); h.rotation.y += (ry - h.rotation.y) * inn; }
      edges.forEach((e) => { const u = clamp((rc - e.t0) / (e.t1 - e.t0), 0, 1); e.m.visible = u > 0; e.m.scale.z = Math.max(.001, u * e.L); });
      const C = objs[act], sc = C.holder.scale.x;
      table.visible = bk.visible = cur.table > .01; table.material.opacity = bk.material.opacity = clamp(cur.table, 0, 1); table.position.y = -.002; bk.material.color.setScalar(1 - .68 * clamp(cur.mono, 0, 1));
      ring.visible = cur.ring > .01; ring.material.uniforms.uA.value = clamp(cur.ring, 0, 1) * cur.sel; ring.material.uniforms.uGo.value = s === 'scan' && S.running && !S.hold && !(calm && calm.matches) ? 1 : 0; ring.material.uniforms.uWalk.value = turnAt(); ring.material.uniforms.uLive.value = P.uCover.value > 0 && P.uCover.value < 1 ? 1 : 0; ring.position.y = .012; ring.scale.setScalar(.88 * Math.max(1, cur.scale / 1.04)); ring.rotation.y = yaw;
      blob.visible = cur.blob > .02 && !(s === 'spaces' && S.plan); blob.material.opacity = cur.blob * .6; blob.position.set(C.holder.position.x, -HALF[act] * sc - .06, C.holder.position.z); blob.scale.setScalar(act === 'carafe' ? 1.7 * sc : 2.5 * sc); blob.scale.y *= act === 'camera' ? 1.15 : 1.2;
      /* points and clipping */
      const st1 = clamp(snapT / .55, 0, 1); P.uSnap.value = still && snapT ? 1 : snapT ? 1 + 2.7 * Math.pow(st1 - 1, 3) + 1.7 * Math.pow(st1 - 1, 2) : 0; P.uGone.value = clamp(snapT / 1.1, 0, 1); P.uPass.value = Math.min(2, S.pass); P.uFine.value = 0; list.forEach((k) => { objs[k].pts.material.blending = cur.build > .5 ? T.AdditiveBlending : T.NormalBlending; }); P.uDir.value = S.pass > 1 && !S.noflip ? -1 : 1;
      P.uTime.value = now; P.uScan.value = clamp(cur.scan, 0, 1); P.uBuildAmt.value = cur.build; P.uGap.value = clamp(cur.gap, 0, 1); list.forEach((k) => { objs[k].pts.visible = k === act && (cur.scan > .02 || cur.build > .02 || cur.gap > .02); });
      grid.visible = cur.grid > .02 && !!CM[act]; grid.material.uniforms.uA.value = clamp(cur.grid, 0, 1); grid.material.uniforms.uS.value = (CM[act] || .1) / S.k; const gs = s === 'library' && S.hidden.length >= list.length ? cur.scale : sc; grid.position.set(C.holder.position.x, -HALF[act] * gs - .004, C.holder.position.z); grid.scale.setScalar(gs); grid.rotation.z = yaw;
      scene.fog.color.setRGB(.047, .034, .028).lerp(fogMono, clamp(cur.mono, 0, 1)); U.uMono.value = clamp(cur.mono, 0, 1); U.uDots.value = 0; U.uTurn.value = rc > 0 ? rc * TAU * .97 : -1; U.uWave.value = ((now * 1.5) % 7) - 1;
      world.updateMatrixWorld(true); const M = C.holder.matrixWorld, up = s === 'build', hf = HALF[act];
      const cy = up ? -hf - .08 + clamp((snapT - .28) / .5, 0, 1) * (hf * 2 + .2) : -hf - .04 + cur.crop * hf * 1.7;
      nrm.set(0, up ? -1 : 1, 0).transformDirection(M); v3.set(0, cy, 0).applyMatrix4(M); if (up || cur.crop > .004) clip.setFromNormalAndCoplanarPoint(nrm, v3); else clip.set(nrm.set(0, 1, 0), 99);
      U.uInv.value.copy(M).invert(); { const q = objs.carafe, fix = act === 'carafe' && s === 'studio' && S.tool === 'mend'; if (q.holder.visible) q.own.uLoc.value.copy(q.holder.matrixWorld).invert(); glide(cur, 'mend', S.mended ? 1 : 0, dt, 5, vel); glide(cur, 'mark', fix ? 1 : 0, dt, 6, vel); q.own.uMend.value = cur.mend; q.own.uMark.value = clamp(cur.mark, 0, 1); fin.uChip.value.copy(C.own.uChip ? C.own.uChip.value : fin.uChip.value); fin.uLoc.value.copy(q.own.uLoc.value); fin.uMend.value = cur.mend; fin.uMark.value = q.own.uMark.value; }
      if (marks.parent !== C.holder) { C.holder.add(marks); mk.length = 0; } marks.visible = s === 'studio' && S.tool === 'measure' && S.two && mk.length > 0; if (marks.visible) { [0, 1].forEach((i) => { const m = marks.children[i + 1]; m.visible = !!mk[i]; if (mk[i]) m.position.copy(mk[i]); }); tape.visible = mk.length > 1; if (tape.visible) { const a = tape.geometry.attributes.position; mk.forEach((p, i) => a.setXYZ(i, p.x, p.y, p.z)); a.needsUpdate = true; } } U.uHf.value = hf; U.uCap.value.set(clamp(cur.cap, 0, 1), S.pass > 2 ? 1 : P.uCover.value, Math.min(2, S.pass), P.uDir.value);
      /* light */
      const hue = TINT[mono_(s) ? 'scan' : act], hk = dt ? 1 - Math.exp(-dt * 6) : 1; tint.lerp(tintTo.setHex(hue[0]), hk); tint2.lerp(tintTo.setHex(hue[1]), hk); rim.color.copy(tint); rim2.color.copy(tint2); rim.intensity = rim2.intensity = act === 'room' ? 1.4 : 10; U.uDep.value = clamp(cur.inn, 0, 1);
      U.uDim.value = cur.dim + (up && snapT > .3 ? 1.2 * Math.exp(-(snapT - .3) * 3.5) : 0); if (s === 'launch') { if (calm && calm.matches) beam = .1; else { beam += dt * .62; if (beam > 1.7) beam = -1.7; } U.uBeam.value = beam; U.uBeamAmt.value += (1.25 - U.uBeamAmt.value) * Math.min(1, dt * 3); } else U.uBeamAmt.value *= Math.exp(-dt * 5);
      const lx = s === 'studio' ? cur.lx : .72, ly = s === 'studio' ? cur.ly : .22; const tb = t.table > .5, lw = s === 'studio' ? Math.min(45, 7 + since * 30) : 7; glide(lamp, 'x', tb ? 2.6 : (lx - .5) * 12, dt, lw); glide(lamp, 'y', tb ? 5.4 : (.46 - ly) * 13 + 1.2, dt, lw); glide(lamp, 'z', tb ? 1.2 : 4.2, dt, lw); glide(lamp, 'i', tb ? 2.6 : s === 'studio' ? 3.6 : 2.2, dt, 7); key.position.set(lamp.x, lamp.y, lamp.z); key.intensity = lamp.i;
      lineMat.opacity = clamp(cur.lines, 0, 1) * .95; list.forEach((k) => { objs[k].lines.visible = cur.lines > .02 && k === act; });
      if (cb.frame) { const labs = (MK[act] || MK.camera).map((l) => { v3.set((l[0] + l[3]) / 2, (l[1] + l[4]) / 2, (l[2] + l[5]) / 2).applyMatrix4(M).project(cam); return [(v3.x + 1) / 2 * W, (1 - v3.y) / 2 * H]; }); let gap = null; if (marks.visible && mk.length > 1) { v3.addVectors(mk[0], mk[1]).multiplyScalar(.5).applyMatrix4(M).project(cam); gap = [(v3.x + 1) / 2 * W, (1 - v3.y) / 2 * H]; } cb.frame({ gap, room: s === 'rscan' ? FOUND.map((f) => { v3.copy(f.p).applyMatrix4(objs.room.holder.matrixWorld).project(cam); return [(v3.x + 1) / 2 * W, (1 - v3.y) / 2 * H, rc > f.at && v3.z < 1 && Math.abs(v3.x) < .82 && inn > .9 ? 1 : 0]; }) : null, turn: rc, labels: labs, lines: clamp(cur.lines, 0, 1), light: [cur.lx, cur.ly], beam: (() => { v3.set(beam, cur.y, .6).project(cam); return (v3.x + 1) / 2 * W; })() }); }
      /* outline: mask the target, then trace its real silhouette */
      if (s === 'scan' && S.sel) {
        if (traced !== act) { traced = act; trace = 0; flash = 0; cb.locked && cb.locked(false); }
        if (trace < 1) { trace = calm && calm.matches ? 1 : Math.min(1, trace + dt * .8); if (!S.part && trace >= .5 && trace - dt * .8 < .5) { flash = .7; cb.check && cb.check(); } if (trace >= 1) { flash = 1; cb.locked && cb.locked(true); } } if (wasPart !== S.part) { if (trace >= 1) flash = 1; wasPart = S.part; }
      } else traced = '';
      flash *= Math.exp(-dt * 3); cur.warn += (((S.running && slowNow) || S.warn ? 1 : 0) - cur.warn) * Math.min(1, dt * 8);
      const outline = cur.mono > .05 && act !== 'room';
      if (outline) {
        const hide = [table, bk, ring, blob, grid, C.pts, lines_(act)].concat(Object.keys(objs).filter((k) => k !== act).map((k) => objs[k].holder)).concat(S.part || trace < .5 ? C.g.children.slice(1) : [], marks).filter((o) => o && o.visible);
        hide.forEach((o) => { o.visible = false; }); scene.overrideMaterial = white; R.setRenderTarget(rt); R.setClearColor(0, 1); R.clear(); R.render(scene, cam); R.setClearColor(0, 0); R.setRenderTarget(null); scene.overrideMaterial = null; hide.forEach((o) => { o.visible = true; });
        v3.set(0, 0, 0).applyMatrix4(M).project(cam); O.uC.value.set((v3.x + 1) / 2, (v3.y + 1) / 2); O.uT.value = Math.min(1, trace * 2); O.uA.value = clamp(cur.mono, 0, 1) * cur.sel; O.uFl.value = flash; O.uW.value = cur.warn;
      }
      R.render(scene, cam);
      if (outline) { R.autoClear = false; R.render(oScene, oCam); R.autoClear = true; }
    }
    function loop(ms) { if (dead) return; raf = requestAnimationFrame(loop); const now = ms / 1000, dt = clamp(now - (last || now), 0, .05); last = now; step(dt, now); }
    /* prepare the other looks in the background, one small piece at a time, so nothing stutters on first use and the app still opens at once */
    { const dot = new T.BoxGeometry(.001, .001, .001), jobs = [() => { R.debug.checkShaderErrors = false; }, () => R.compile(oScene, oCam), () => { R.setRenderTarget(rt); const q = new T.Scene(); q.fog = scene.fog; q.add(new T.Mesh(dot, white)); R.compile(q, cam); R.setRenderTarget(null); }];
      jobs.push(() => { if (S.screen !== 'scan') reach('camera'); });
      [clay, wire, ice].forEach((m) => jobs.push(() => { const g = new T.Mesh(dot, m); g.receiveShadow = true; scene.add(g); R.compile(scene, cam); scene.remove(g); }));
      scene.traverse((o) => { if (o.material) Object.values(o.material).forEach((v) => { if (v && v.isTexture && v.image && !v.isRenderTargetTexture) jobs.push(() => R.initTexture(v)); }); });
      /* one material per step: compile() walks scene.traverse, so hand it a single object each time */
      { const met = new Set(); scene.traverse((o) => { if (!o.material) return; const k = [].concat(o.material).map((m) => m.uuid).join() + !!o.receiveShadow; if (met.has(k)) return; met.add(k); jobs.push(() => { scene.traverse = (f) => f(o); try { R.compile(scene, cam); } finally { delete scene.traverse; } }); }); }
      const run = () => { if (dead || !jobs.length) return; jobs.shift()(); setTimeout(run, 40); }; let seen = 0; const wait = () => { if (dead) return; if (++seen > 80) run(); else requestAnimationFrame(wait); }; requestAnimationFrame(wait); }
    raf = requestAnimationFrame(loop);
    return {
      state: S, P, cur, objs, shot() { step(0, last); return R.domElement; },
      set(o) {
        const was = S.screen, off = o.screen === 'list' || o.screen === 'settings'; if (off) o = Object.assign({}, o, { screen: was, idx: S.idx, choice: S.choice }); else if (hid && was) warp = true; const back = hid; hid = off;
        const a = shown(), old = Object.assign({}, S); Object.assign(S, o); const b = shown();
        if (a !== b && !back && !off && was !== 'scan' && !(was === 'library' && o.screen === 'library')) { Object.assign(S, old); if (cb.cut) cb.cut(); Object.assign(S, o); Object.entries(objs).forEach(([k, q]) => { q.s = k === b ? .9 : 0; q.v = {}; q.mode = ''; q.x = q.z = 0; }); if (b !== 'room') yaw = -.42; turnv.yaw = 0; cur.car = S.idx; vel.car = 0; } if (o.screen === 'build' && was !== 'build') { P.uBuild.value = 0; snapT = 0; } if (o.finish) setFinish(o.finish); },
      cover(v) { P.uCover.value = v; bins.fill(0); for (let b = 0; b < Math.round(v * BINS); b++) bins[b] = 1; walk = v; ticks(); if (!v) list.forEach((k) => { snap[k] = objs[k].pts.geometry.userData.aS.slice(); }); },
      fresh() { wipe(); this.cover(0); },
      /* start this round again, keeping the dots from earlier rounds */
      redo() { if (!snap.camera) wipe(); list.forEach((k) => { if (snap[k]) { objs[k].pts.geometry.userData.aS.set(snap[k]); objs[k].pts.geometry.attributes.aS.needsUpdate = true; } }); this.cover(0); },
      /* fast-forward to a point in the scan by taking the same views */
      sim(pass, v) { const k = shown(); wipe(); for (let p = 1; p <= pass; p++) { if (p === pass) this.cover(0); for (let b = 0; b < (p < pass ? BINS : Math.round(v * BINS)); b++) { stand(b, p, S.noflip); take(k, p > 2, -9); } } this.cover(v); return share(k); },
      load(i) { const v = load(list[i]); this.cover(0); return v; },
      keep(i) { const k = list[i]; (older[k] = older[k] || []).push(kept[k]); kept[k] = objs[k].pts.geometry.userData.aS.slice(); },
      undo(i) { const k = list[i]; if (older[k] && older[k].length) kept[k] = older[k].pop(); },
      again(i, v) { const k = list[i]; load(k); this.cover(0); for (let b = 0; b < Math.round(v * BINS); b++) { stand(b, 1, false); seenAt.setLength(6.8); take(k, true, -9); } this.cover(v); return share(k); },
      dots() { const u = reach(shown()); let seen = 0, fine = 0; const sides = [0, 0, 0, 0]; for (let i = 0; i < u.N; i++) if (u.aS[i * 2] > 0) { if (i < u.NF) { seen++; sides[(Math.atan2(u.nor[i * 3 + 2], u.nor[i * 3]) / TAU + 1.125) % 1 * 4 | 0]++; } else fine++; } let low = 0; for (let i = 0; i < u.NF; i++) if (u.aS[i * 2] > 0 && u.nor[i * 3 + 1] < -.9) low++; return { seen, fine, low, sides, share: share(shown()), walk: turnAt(), views: bins.reduce((a, b) => a + b, 0) }; }, setBuild(v) { P.uBuild.value = v; snapT = 0; }, room(v) { rc = v; }, warp() { warp = true; },
      WALLS: WT, FOUND: FOUND.map((f) => ({ name: f.name, at: f.at })),
      down(x, y) { S.home = false; turnv.yaw = 0; drag = { x, y, sx: x, t: performance.now() }; yv = 0; },
      move(x, y) { if (!drag) return; const dx = x - drag.x, dy = y - drag.y, dt = Math.max(8, performance.now() - drag.t) / 1000; if (S.screen === 'room') { cur.ox = clamp(cur.ox + dx * .0058, -.75, .75); cur.oz = clamp(cur.oz + dy * .011, -1.3, 1); } else if (S.screen === 'scan') { if (S.running) walk += dx * .011 / TAU; } else if (S.screen !== 'scan' && S.screen !== 'library' && !(S.screen === 'spaces' && S.plan)) { yaw += dx * .011; yv = clamp(.6 * yv + .4 * dx * .011 / dt, -7, 7); pd = clamp(pd + dy * .006, -.5, .6); } if (S.screen === 'library' && S.hidden.length < 2) { cur.car -= dx / 300; vel.car = clamp(.6 * (vel.car || 0) - .4 * dx / 300 / dt, -9, 9); } Object.assign(drag, { x, y, t: performance.now() }); },
      up(x) { const d = drag; drag = null; if (d && S.screen === 'library' && Math.abs(x - d.sx) > 10) { if (performance.now() - d.t > 90) vel.car = 0; const go = S.hidden.length < 2 ? cur.car + (vel.car || 0) * .16 - (S.idx + 3 * Math.round((cur.car - S.idx) / 3)) : 0; return go > .32 ? 1 : go < -.32 ? -1 : 0; } return 0; },
      pick(x, y) { let best = -1, bd = 105; list.forEach((k, i) => { const o = objs[k]; if (!o.holder.visible) return; v3.set(0, 0, 0).applyMatrix4(o.holder.matrixWorld).project(cam); const d = Math.hypot((v3.x + 1) / 2 * W - x, (1 - v3.y) / 2 * H - y); if (d < bd) { bd = d; best = i; } }); return best; },
      /* a real distance on the model, in centimetres; null until there are two points */
      point(x, y) { const h = hit(x, y); if (!h) return undefined; if (mk.length > 1) mk.length = 0; mk.push(objs[shown()].holder.worldToLocal(h.point.clone())); return mk.length > 1 ? mk[0].distanceTo(mk[1]) / CM[shown()] : null; }, clearPoints() { mk.length = 0; },
      where(x, y, z) { const o = objs[shown()].holder; o.updateWorldMatrix(true, false); v3.set(x, y, z).applyMatrix4(o.matrixWorld).project(cam); return [(v3.x + 1) / 2 * W, (1 - v3.y) / 2 * H]; },
      extra(x, y) { let h = hit(x, y); for (let i = 0; !h && i < 8; i++) h = hit(x + Math.cos(i * TAU / 8) * 14, y + Math.sin(i * TAU / 8) * 14); if (!h) return null; const g = objs[shown()].g; let o = h.object; while (o.parent !== g) o = o.parent; return g.children.indexOf(o) > 0; },
      tilt(x, y) { px = x; py = y; },
      spin(d) { S.home = false; if (S.screen === 'scan') { if (S.running) walk += d * .05; } else yv = d * 2.4; },
      turn(d) { S.home = false; yaw += d; },
      home() { yv = 0; yaw = ((yaw + .42 + Math.PI) % TAU + TAU) % TAU - Math.PI - .42; S.home = true; },
      jump(sec) { cancelAnimationFrame(raf); for (let i = 0; i < sec * 30; i++) step(1 / 30, (last += 1 / 30)); },
      destroy() { dead = true; cancelAnimationFrame(raf); R.dispose(); pm.dispose(); }
    };
  }
  window.ScanStage = { create };
})();
