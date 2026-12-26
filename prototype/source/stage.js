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
    const rim = new T.DirectionalLight(0xdfeaff, 3.4); rim.position.set(-4, 3, -5); scene.add(rim);

    /* textures */
    const tex = (w, h, draw, rx, ry) => { const c = document.createElement('canvas'); c.width = w; c.height = h; draw(c.getContext('2d'), w, h); const t = new T.CanvasTexture(c); t.wrapS = t.wrapT = T.RepeatWrapping; t.repeat.set(rx || 1, ry || 1); t.anisotropy = 8; return t; };
    let sd = 7; const rnd = () => (sd = (sd * 16807) % 2147483647) / 2147483647;
    const grain = tex(256, 256, (g, w, h) => { g.fillStyle = '#777'; g.fillRect(0, 0, w, h); for (let i = 0; i < 2600; i++) { const s = 70 + rnd() * 120 | 0; g.fillStyle = `rgb(${s},${s},${s})`; g.beginPath(); g.arc(rnd() * w, rnd() * h, 1.5 + rnd() * 2.6, 0, 7); g.fill(); } }, 5, 3);
    const holes = tex(64, 64, (g) => { g.fillStyle = '#fff'; g.fillRect(0, 0, 64, 64); g.fillStyle = '#111'; [[16, 16], [48, 48]].forEach(([x, y]) => { g.beginPath(); g.arc(x, y, 8, 0, 7); g.fill(); }); }, 46, 14);
    const wood = tex(1024, 1024, (g, w, h) => { g.fillStyle = '#4a3123'; g.fillRect(0, 0, w, h); for (let i = 0; i < 1500; i++) { const y = rnd() * h, d = rnd(); g.strokeStyle = d > .5 ? `rgba(24,14,9,${.06 + rnd() * .16})` : `rgba(150,108,76,${.04 + rnd() * .09})`; g.lineWidth = .6 + rnd() * 2.4; g.beginPath(); g.moveTo(0, y); for (let x = 0; x <= w; x += 64) g.lineTo(x, y + Math.sin(x * .006 + y * .02) * 7); g.stroke(); } for (let y = 0; y < h; y += 256) { g.fillStyle = 'rgba(10,6,4,.6)'; g.fillRect(0, y, w, 3); } }, 1.6, 1.1);
    wood.encoding = T.sRGBEncoding;

    /* a shared "beam" of depth light that any material can receive */
    const U = { uBeam: { value: -9 }, uBeamAmt: { value: 0 }, uDim: { value: 1 }, uMono: { value: 0 }, uDots: { value: 0 }, uWave: { value: 0 }, uDpr: { value: R.getPixelRatio() } };
    let own = { uFade: { value: 1 }, uHot: { value: 0 } };
    const beamed = (m) => { const mine = own; m.side = T.DoubleSide; m.onBeforeCompile = (s) => {
      Object.assign(s.uniforms, U, mine);
      s.vertexShader = s.vertexShader.replace('#include <common>', '#include <common>\nvarying vec3 vWp;').replace('#include <project_vertex>', '#include <project_vertex>\nvWp=(modelMatrix*vec4(transformed,1.)).xyz;');
      s.fragmentShader = s.fragmentShader.replace('#include <common>', '#include <common>\nvarying vec3 vWp;uniform float uBeam,uBeamAmt,uDim,uMono,uDots,uWave,uDpr,uFade,uHot;')
        .replace('#include <output_fragment>', 'if(uFade<.999&&fract(sin(dot(floor(gl_FragCoord.xy/uDpr/1.5),vec2(12.99,78.23)))*43758.5)>uFade)discard;vec2 cell=fract(gl_FragCoord.xy/(uDpr*7.))-.5;float dt=smoothstep(.24,.12,length(cell));float bd=vWp.x-uBeam;float bl=dot(outgoingLight,vec3(.35))+.05;float bw=exp(-bd*bd*13.);outgoingLight=outgoingLight*uDim+uBeamAmt*(mix(vec3(.4,.68,.9),vec3(1.),bw)*bw*(.05+bl*1.7)+vec3(.62,.93,1.)*dt*smoothstep(.62,0.,abs(bd))*.55+vec3(1.)*exp(-bd*bd*2600.));float lm=dot(outgoingLight,vec3(.3,.59,.11));outgoingLight=mix(outgoingLight,vec3(.9,.97,1.)*(lm*(.5+uHot*1.25)+uHot*.02),uMono);float far=distance(vWp,cameraPosition)-7.;float pw=exp(-pow((far-uWave)*2.4,2.));outgoingLight+=uDots*dt*vec3(.6,.92,1.)*(.05+pw*.85);\n#include <output_fragment>');
    }; return m; };
    const mat = (color, rough, metal, o) => beamed(new T.MeshPhysicalMaterial(Object.assign({ color, roughness: rough, metalness: metal }, o || {})));
    const mesh = (g, m, x, y, z, p) => { const o = new T.Mesh(g, m); o.position.set(x || 0, y || 0, z || 0); o.castShadow = o.receiveShadow = true; p.add(o); return o; };
    const rbox = (w, h, d, r, b) => { const s = new T.Shape(), x = w / 2, y = h / 2; s.moveTo(-x + r, -y); s.lineTo(x - r, -y); s.absarc(x - r, -y + r, r, -Math.PI / 2, 0); s.lineTo(x, y - r); s.absarc(x - r, y - r, r, 0, Math.PI / 2); s.lineTo(-x + r, y); s.absarc(-x + r, y - r, r, Math.PI / 2, Math.PI); s.lineTo(-x, -y + r); s.absarc(-x + r, -y + r, r, Math.PI, Math.PI * 1.5); b = b === undefined ? .015 : b; const g = new T.ExtrudeGeometry(s, { depth: Math.max(.001, d - 2 * b), bevelEnabled: b > 0, bevelSize: b, bevelThickness: b, bevelOffset: -b, bevelSegments: 4, curveSegments: 14 }); g.translate(0, 0, -(d - 2 * b) / 2); return g; };
    const lathe = (p, n) => new T.LatheGeometry(p.map((q) => new T.Vector2(q[0], q[1])), n || 96);
    const smooth = (p, n) => new T.SplineCurve(p.map((q) => new T.Vector2(q[0], q[1]))).getPoints(n || 70).map((v) => [Math.max(0, v.x), v.y]);

    /* ---- objects ---- */
    function camera() {
      const g = new T.Group(), silver = mat(0xc9ccd1, .24, 1), black = mat(0x141416, .34, .5), hide = mat(0x1b1a1b, .62, 0, { bumpMap: grain, bumpScale: .012 }), dark = mat(0x08080a, .3, .4), glass = mat(0x1b2440, .04, .1, { clearcoat: 1, envMapIntensity: 1.7 });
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
      const g = new T.Group(), cer = mat(0xe9e4dc, .32, 0, { clearcoat: .8, clearcoatRoughness: .18 }), oak = mat(0x9a6a43, .5, 0), steel = mat(0xd0d3d8, .2, 1);
      mesh(lathe(smooth([[0, -.68], [.3, -.68], [.4, -.63], [.47, -.42], [.43, -.12], [.26, .17], [.155, .34], [.17, .52], [.27, .68], [.255, .685], [.15, .5], [.13, .34], [.2, .15]], 110)), cer, 0, 0, 0, g);
      mesh(lathe(smooth([[.15, .22], [.232, .22], [.205, .33], [.2, .42], [.215, .48], [.16, .48]], 40)), oak, 0, 0, 0, g); mesh(new T.TorusGeometry(.207, .012, 12, 80), steel, 0, .35, 0, g).rotation.x = Math.PI / 2;
      return g;
    }
    function speaker() {
      const g = new T.Group(), alu = mat(0xb9bcc3, .32, 1, { bumpMap: holes, bumpScale: -.01, roughnessMap: null }), base = mat(0x1c1c1f, .55, .1), band = mat(0xa56b3f, .6, 0, { bumpMap: grain, bumpScale: .004 });
      mesh(lathe(smooth([[0, .27], [.25, .262], [.5, .2], [.64, .07], [.66, -.02]], 60)), alu, 0, 0, 0, g);
      mesh(lathe(smooth([[.66, -.02], [.62, -.12], [.45, -.21], [.2, -.235], [0, -.24]], 50)), base, 0, 0, 0, g); mesh(new T.TorusGeometry(.662, .009, 12, 120), mat(0xe6e8ec, .15, 1), 0, -.02, 0, g).rotation.x = Math.PI / 2;
      const s = new T.CatmullRomCurve3([[.63, -.03, .05], [.78, -.06, .16], [.8, -.12, .34], [.66, -.14, .46], [.52, -.07, .4]].map((p) => new T.Vector3(...p))); mesh(new T.TubeGeometry(s, 50, .018, 10), band, 0, 0, 0, g);
      return g;
    }
    function chair() {
      const g = new T.Group(), fab = mat(0xb8a58e, .85, 0, { bumpMap: grain, bumpScale: .006 }), leg = mat(0x2a1c14, .4, 0);
      const seat = mesh(rbox(.82, .74, .17, .12, .05), fab, 0, -.12, .06, g); seat.rotation.x = -Math.PI / 2 + .1;
      const back = mesh(rbox(.84, .82, .16, .2, .06), fab, 0, .27, -.33, g); back.rotation.x = -.26;
      [-1, 1].forEach((s) => { const a = mesh(rbox(.72, .34, .12, .13, .045), fab, s * .45, .03, .04, g); a.rotation.y = Math.PI / 2; [-1, 1].forEach((f) => { const l = mesh(new T.CylinderGeometry(.022, .014, .42, 20), leg, s * .34, -.4, f * .26 + .04, g); l.rotation.set(-f * .16, 0, s * .14); }); });
      return g;
    }
    function room() {
      const g = new T.Group(), wall = mat(0xd9d8d5, .9, 0), floor = mat(0xffffff, .55, 0, { map: wood }), fab = mat(0x5f6a72, .9, 0), oak = mat(0x8a5d3b, .5, 0), rug = mat(0xcabfae, 1, 0), dk = mat(0x222326, .5, .3), leaf = mat(0x4d6b46, .7, 0), glow = mat(0xffe2b0, .5, 0, { emissive: 0xffb866, emissiveIntensity: 1.6 });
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
    const P = { uCover: { value: 0 }, uScan: { value: 0 }, uBuild: { value: 0 }, uBuildAmt: { value: 0 }, uGap: { value: 0 }, uTime: { value: 0 }, uPx: { value: R.getPixelRatio() } };
    const spectrum = 'vec3 spec(float t){t=clamp(t,0.,1.);return t<.5?mix(vec3(1.),vec3(.5,.9,1.),t*2.):mix(vec3(.5,.9,1.),vec3(.28,.5,.72),t*2.-1.);}';
    function cloud(g, half, name) {
      g.updateMatrixWorld(true); const tris = [], cum = []; let sum = 0; const a = new T.Vector3(), b = new T.Vector3(), c = new T.Vector3();
      g.traverse((o) => { if (!o.isMesh) return; const p = o.geometry.attributes.position, ix = o.geometry.index, n = ix ? ix.count : p.count; for (let i = 0; i < n; i += 3) { const v = [0, 1, 2].map((k) => new T.Vector3().fromBufferAttribute(p, ix ? ix.getX(i + k) : i + k).applyMatrix4(o.matrixWorld)); b.subVectors(v[1], v[0]); c.subVectors(v[2], v[0]); a.crossVectors(b, c); const s = a.length() / 2; if (s < 1e-9) continue; sum += s; cum.push(sum); tris.push([v, a.clone().normalize()]); } });
      const G = { camera: [[-.6, -.1, .15], [-.22, -.3, .17]], carafe: [[-.2, -.2, .4], [.24, -.48, .38]], speaker: [[-.32, .12, .42], [.2, .02, .6]] }[name];
      const N = 13000, pos = new Float32Array(N * 3), nor = new Float32Array(N * 3), ran = new Float32Array(N * 3);
      for (let i = 0; i < N; i++) { const r = rnd() * sum; let lo = 0, hi = cum.length - 1; while (lo < hi) { const m = lo + hi >> 1; cum[m] < r ? lo = m + 1 : hi = m; } const [v, n] = tris[lo]; let u = rnd(), w = rnd(); if (u + w > 1) { u = 1 - u; w = 1 - w; } a.copy(v[0]).multiplyScalar(1 - u - w).addScaledVector(v[1], u).addScaledVector(v[2], w); if (n.dot(a) < 0) n.negate(); a.toArray(pos, i * 3); n.toArray(nor, i * 3); ran[i * 3] = rnd(); ran[i * 3 + 1] = rnd(); ran[i * 3 + 2] = rnd(); }
      const q = new T.BufferGeometry(); q.setAttribute('position', new T.BufferAttribute(pos, 3)); q.setAttribute('aN', new T.BufferAttribute(nor, 3)); q.setAttribute('aR', new T.BufferAttribute(ran, 3));
      const m = new T.ShaderMaterial({ transparent: true, depthWrite: false, blending: T.AdditiveBlending, uniforms: Object.assign({ uHalf: { value: half }, uG1: { value: new T.Vector3(...G[0]) }, uG2: { value: new T.Vector3(...G[1]) } }, P),
        vertexShader: spectrum + `attribute vec3 aN,aR;uniform float uCover,uScan,uBuild,uBuildAmt,uGap,uTime,uPx,uHalf;uniform vec3 uG1,uG2;varying vec3 vC;varying float vA;
        void main(){vec3 p=position;float al=0.;float ang=fract((atan(p.z,p.x)-1.5708)/6.28318);
        float r=clamp((uCover*1.06-ang)/.06,0.,1.);float e=1.-pow(1.-r,3.);
        vec3 sp=p+aN*(1.-e)*(.12+aR.x*.6)+vec3(sin(uTime*2.+aR.y*6.),cos(uTime*1.7+aR.z*6.),0.)*(1.-e)*.05;
        float sa=step(.001,r)*mix(.95,.3,smoothstep(.5,1.,r))*step(ang,uCover*1.06);
        float hy=(p.y+uHalf)/(2.*uHalf);float t=clamp((uBuild*1.45-hy*.95-aR.z*.12)/.34,0.,1.);float te=t*t*(3.-2.*t);
        float th=aR.x*6.28318+uTime*(.25+aR.y*.35)+(1.-te)*2.;float rad=.55+aR.y*.75;vec3 cl=vec3(cos(th)*rad,(aR.z-.5)*1.9+sin(uTime*.8+aR.x*9.)*.06,sin(th)*rad);
        vec3 bp=mix(cl,p,te);float ba=mix(.75,1.,te)*(1.-smoothstep(.96,1.,t)*.85)*(1.-smoothstep(.97,1.,uBuild));
        float g1=max(smoothstep(.24,.05,distance(p,uG1)),smoothstep(.2,.04,distance(p,uG2)));float ga=g1*uGap*(.6+.4*sin(uTime*3.+aR.x*2.));
        p=mix(p,sp,uScan);p=mix(p,bp,uBuildAmt);al=max(max(sa*uScan,ba*uBuildAmt),ga);
        vec4 mv=modelViewMatrix*vec4(p+aN*.006,1.);gl_Position=projectionMatrix*mv;gl_PointSize=uPx*(1.3+aR.y*1.5)*(9./-mv.z)*(1.+.35*uGap+.9*uBuildAmt+.25*uScan);
        vC=mix(spec((-mv.z-8.3)/1.5),vec3(1.,.71,.15),step(.01,ga)*uGap);vA=al;}`,
        fragmentShader: 'varying vec3 vC;varying float vA;void main(){float d=length(gl_PointCoord-.5);if(vA<.01||d>.5)discard;gl_FragColor=vec4(vC,vA*smoothstep(.5,.15,d));}' });
      const pts = new T.Points(q, m); pts.frustumCulled = false; return pts;
    }
    const clip = new T.Plane(new T.Vector3(0, 1, 0), 99);
    Object.entries({ camera, carafe, speaker, chair, room }).forEach(([k, f]) => {
      own = { uFade: { value: 1 }, uHot: { value: 0 } }; const mine = own; const holder = new T.Group(), g = f(); const pts = list.includes(k) ? cloud(g, HALF[k], k) : null;
      g.traverse((o) => { if (o.isMesh) { o.userData.m = o.material; if (list.includes(k)) o.material.clippingPlanes = [clip]; } });
      holder.add(g); if (pts) holder.add(pts); world.add(holder); objs[k] = { holder, g, pts, s: 0, x: 0, z: 0, yaw: 0, own: mine, fade: 1 };
    });
    /* alternate finishes */
    const clay = beamed(new T.MeshPhysicalMaterial({ color: 0xc9c7c3, roughness: .78, clippingPlanes: [clip] }));
    const wire = new T.MeshBasicMaterial({ color: 0xdfe6ee, wireframe: true, transparent: true, opacity: .2, clippingPlanes: [clip] });
    const ice = beamed(new T.MeshPhysicalMaterial({ color: 0xdcecff, roughness: .03, metalness: .1, transparent: true, opacity: .3, envMapIntensity: 3.4, depthWrite: false, clippingPlanes: [clip] }));
    let finish = 'colour';
    const setFinish = (f) => { if (f === finish) return; finish = f; list.forEach((k) => objs[k].g.traverse((o) => { if (o.isMesh) o.material = { clay, wireframe: wire, glass: ice }[f] || o.userData.m; })); };

    /* contact shadow, table, blurred room behind the table, orbit ring */
    own = { uFade: { value: 1 }, uHot: { value: .12 } };
    const blob = new T.Mesh(new T.PlaneGeometry(1, 1), new T.MeshBasicMaterial({ transparent: true, depthWrite: false, toneMapped: false, map: tex(128, 128, (g) => { const r = g.createRadialGradient(64, 64, 4, 64, 64, 63); r.addColorStop(0, 'rgba(0,0,0,.85)'); r.addColorStop(.5, 'rgba(0,0,0,.35)'); r.addColorStop(1, 'rgba(0,0,0,0)'); g.fillStyle = r; g.fillRect(0, 0, 128, 128); }) })); blob.rotation.x = -Math.PI / 2; world.add(blob);
    const table = new T.Mesh(new T.PlaneGeometry(9, 8.2), new T.MeshPhysicalMaterial({ map: wood, roughness: .42, clearcoat: .25, clearcoatRoughness: .4, transparent: true, envMapIntensity: .45 })); table.rotation.x = -Math.PI / 2; table.receiveShadow = true; table.geometry.translate(0, -.9, 0); world.add(table);
    const bk = new T.Mesh(new T.PlaneGeometry(12, 9), new T.MeshBasicMaterial({ transparent: true, depthWrite: false, fog: false, toneMapped: false, map: tex(512, 384, (g, w, h) => { const l = g.createLinearGradient(0, 0, 0, h); l.addColorStop(0, '#1b191b'); l.addColorStop(.42, '#4a403b'); l.addColorStop(1, '#4a403b'); g.fillStyle = l; g.fillRect(0, 0, w, h); const o = (x, y, r, c, a) => { const q = g.createRadialGradient(x, y, 0, x, y, r); q.addColorStop(0, c + a + ')'); q.addColorStop(1, c + '0)'); g.fillStyle = q; g.fillRect(0, 0, w, h); }; o(205, 100, 60, 'rgba(255,196,128,', '.55'); o(300, 80, 80, 'rgba(178,196,220,', '.22'); o(330, 120, 40, 'rgba(255,170,96,', '.3'); o(110, 220, 80, 'rgba(70,92,74,', '.6'); }) })); beamed(bk.material); beamed(table.material); bk.position.set(0, 1.4, -5); scene.add(bk); bk.renderOrder = -5; table.renderOrder = -4;
    const ringG = new T.BufferGeometry(), rp = [], ra = []; for (let i = 0; i < 120; i++) { const big = i % 10 === 0, a = (i + .34) / 120, b = (i + .66) / 120, pt = (r, t) => { const th = t * TAU + Math.PI / 2; return [Math.cos(th) * r, 0, Math.sin(th) * r]; }; [[1.0, a], [big ? 1.12 : 1.06, a], [big ? 1.12 : 1.06, b], [1.0, a], [big ? 1.12 : 1.06, b], [1.0, b]].forEach(([r, t]) => { rp.push(...pt(r, t)); ra.push((i + .5) / 120); }); }
    ringG.setAttribute('position', new T.Float32BufferAttribute(rp, 3)); ringG.setAttribute('aT', new T.Float32BufferAttribute(ra, 1));
    const ring = new T.Mesh(ringG, new T.ShaderMaterial({ transparent: true, side: T.DoubleSide, depthWrite: false, uniforms: Object.assign({ uA: { value: 0 } }, P), vertexShader: spectrum + 'attribute float aT;uniform float uCover,uTime;varying vec4 vC;void main(){float f=step(aT,uCover);float n=smoothstep(.05,0.,abs(aT-uCover))*step(.004,uCover)*step(uCover,.995);vC=vec4(vec3(1.),mix(.3,1.,f));vC.rgb=mix(vC.rgb,vec3(.5,.92,1.),n);vec3 p=position;p.y+=n*.03;gl_Position=projectionMatrix*modelViewMatrix*vec4(p,1.);}', fragmentShader: 'varying vec4 vC;uniform float uA;void main(){gl_FragColor=vec4(vC.rgb,vC.a*uA);}' })); world.add(ring);

    /* measuring lines */
    const EXT = { camera: [.69, .39, .2], carafe: [.47, .69, .47], speaker: [.66, .25, .66] }, MK = {}, lineMat = new T.LineBasicMaterial({ color: 0xffffff, transparent: true, opacity: 0, toneMapped: false, fog: false });
    list.forEach((k) => { const [x, y, z] = EXT[k], g = .13, m = MK[k] = [[-x, -y - g, z, x, -y - g, z], [-x - g, -y, z * .5, -x - g, y, z * .5], [x + g, -y, -z, x + g, -y, z]], q = []; m.forEach((l, i) => { q.push(...l); [0, 3].forEach((o) => { const a = l.slice(o, o + 3), b = a.slice(), ax = i === 1 ? 0 : 1; a[ax] -= .035; b[ax] += .035; q.push(...a, ...b); }); }); const lg = new T.BufferGeometry(); lg.setAttribute('position', new T.Float32BufferAttribute(q, 3)); objs[k].lines = new T.LineSegments(lg, lineMat); objs[k].holder.add(objs[k].lines); });

    const grid = new T.Mesh(new T.PlaneGeometry(6, 6), new T.ShaderMaterial({ transparent: true, depthWrite: false, side: T.DoubleSide, uniforms: { uS: { value: .1 }, uA: { value: 0 } }, vertexShader: 'varying vec2 vP;void main(){vP=position.xy;gl_Position=projectionMatrix*modelViewMatrix*vec4(position,1.);}', fragmentShader: 'varying vec2 vP;uniform float uS,uA;float ln(vec2 p,float w){vec2 f=abs(fract(p-.5)-.5)/fwidth(p);return 1.-min(min(f.x,f.y)/w,1.);}void main(){float r=length(vP);float a=(ln(vP/uS,1.)*.16+ln(vP/uS/5.,1.2)*.34)*smoothstep(2.5,.3,r);gl_FragColor=vec4(.78,.9,1.,a*uA);}', extensions: { derivatives: true } })); grid.rotation.x = -Math.PI / 2; grid.renderOrder = -3; world.add(grid);
    const CM = { camera: .1, carafe: .0575, speaker: .0993 };
    const pr = R.getPixelRatio(), rt = new T.WebGLRenderTarget(W * pr, H * pr), white = new T.MeshBasicMaterial({ color: 0xffffff, side: T.DoubleSide, fog: false, toneMapped: false });
    const oScene = new T.Scene(), oCam = new T.OrthographicCamera(-1, 1, 1, -1, 0, 1), O = { tM: { value: rt.texture }, uRes: { value: new T.Vector2(W * pr, H * pr) }, uC: { value: new T.Vector2() }, uT: { value: 0 }, uA: { value: 0 }, uFl: { value: 0 }, uW: { value: 0 }, uPr: { value: pr }, uTime: P.uTime };
    oScene.add(new T.Mesh(new T.PlaneGeometry(2, 2), new T.ShaderMaterial({ transparent: true, depthTest: false, depthWrite: false, uniforms: O, vertexShader: 'varying vec2 vU;void main(){vU=uv;gl_Position=vec4(position.xy,0.,1.);}', fragmentShader: `varying vec2 vU;uniform sampler2D tM;uniform vec2 uRes,uC;uniform float uT,uA,uFl,uW,uPr,uTime;
      float mx(float r){float m=0.;for(int i=0;i<12;i++){float a=float(i)*.5236;m=max(m,texture2D(tM,vU+vec2(cos(a),sin(a))*r*uPr/uRes).r);}return m;}
      void main(){float m=texture2D(tM,vU).r;float e=mx(2.1)*(1.-m);float g=(mx(4.)+mx(7.)+mx(11.))/3.*(1.-m);vec2 d=(vU-uC)*uRes;float a=fract(atan(d.x,d.y)/6.28318+.5);
      float on=smoothstep(uT+.002,uT-.002,a);float hd=(1.-step(1.,uT))*smoothstep(.05,0.,abs(a-uT));float ds=mix(1.,step(fract(a*44.-uTime*.6),.55),uW);
      vec3 c=mix(vec3(.5,.93,1.),vec3(1.,.72,.16),uW);float al=(e+g*.26)*on*ds+hd*(e+g*.9)+m*uFl*.3;gl_FragColor=vec4(mix(c,vec3(1.),hd*.8+uFl*.4),clamp(al,0.,1.)*uA);}` })));
    const fogMono = new T.Color().setRGB(.03, .033, .036); let trace = 0, traced = '', flash = 0, slowNow = false;

    /* ---- state and motion ---- */
    const S = { screen: 'launch', idx: 0, choice: 'camera', tool: 'light', plan: false, light: [.74, .24], crop: 0, running: false, limit: .92 };
    const cur = { y: 0, pitch: .1, scale: 1, table: 0, ring: 0, scan: 0, build: 0, gap: 0, dim: 1, lines: 0, grid: 0, mono: 0, warn: 0, ox: 0, oz: 0, car: 0, crop: 0, lx: .74, ly: .24, blob: 1, labels: 0 }, vel = {};
    let yaw = .5, yv = 0, pd = 0, drag = null, last = 0, beam = -1.6, raf = 0, dead = false, lastScreen = '', px = 0, py = 0;
    function target() {
      const s = S.screen, t = { y: s === 'library' ? .62 : .3, pitch: .16, scale: 1.18, table: 0, ring: 0, scan: 0, build: 0, gap: 0, dim: 1, lines: 0, car: S.idx, blob: .75, crop: 0, grid: 1, mono: 0 };
      if (s === 'launch') Object.assign(t, { y: .42, scale: 1.2, dim: .05, blob: 0, grid: 0 });
      if (s === 'choose') Object.assign(t, { y: .72, scale: S.choice === 'room' ? .92 : .98, pitch: S.choice === 'room' ? .5 : .2, grid: 0 });
      if (s === 'scan') Object.assign(t, { y: -.02, scale: .98, pitch: .52, table: 1, ring: 1, scan: 1, blob: 0, grid: 0, mono: 1 });
      if (s === 'review') Object.assign(t, { y: .5, scale: 1.16, gap: S.limit < 1 ? 1 : 0 });
      if (s === 'build') Object.assign(t, { y: .38, scale: 1.08, build: 1, blob: 0, grid: .8 });
      if (s === 'studio') Object.assign(t, { y: .22, scale: S.tool === 'measure' ? .94 : 1.24, lines: S.tool === 'measure' ? 1 : 0, crop: S.tool === 'crop' ? S.crop : S.crop });
      if (s === 'export') Object.assign(t, { y: 1.12, scale: .92 });
      if (s === 'room') Object.assign(t, { y: -.12, scale: .86, pitch: .46, table: 1, blob: 0, grid: 0 });
      if (s === 'spaces') Object.assign(t, { y: .34, scale: S.plan ? .98 : .96, pitch: S.plan ? Math.PI / 2 : .6, grid: 0 });
      return t;
    }
    const spring = (k, to, dt, w) => { if (calm && calm.matches) { cur[k] = to; vel[k] = 0; return; } vel[k] = vel[k] || 0; const n = Math.max(1, Math.ceil(dt / .008)), h = dt / n; for (let i = 0; i < n; i++) { vel[k] += (w * w * (to - cur[k]) - 2 * w * .86 * vel[k]) * h; cur[k] += vel[k] * h; } };
    const v3 = new T.Vector3(), nrm = new T.Vector3();
    function shown() { return S.screen === 'choose' ? S.choice : S.screen === 'spaces' ? 'room' : ['library', 'studio', 'export', 'room', 'scan', 'review', 'build'].includes(S.screen) ? list[S.idx] : 'camera'; }
    const lines_ = (k) => objs[k] && objs[k].lines;
    function step(dt, now) {
      const t = target(), s = S.screen, w = 9;
      if (s !== lastScreen) { if (s === 'spaces') yaw = -.0; if (s === 'launch') beam = -1.6; if (['library', 'review', 'studio', 'choose', 'export'].includes(s) && lastScreen) { yaw = ((yaw + Math.PI) % TAU + TAU) % TAU - Math.PI; } pd = 0; if (s === 'room') { cur.ox = 0; cur.oz = 0; } lastScreen = s; }
      ['y', 'pitch', 'scale', 'table', 'ring', 'scan', 'gap', 'dim', 'lines', 'car', 'blob', 'crop', 'grid', 'mono'].forEach((k) => spring(k, t[k], dt, w)); spring('lx', S.light[0], dt, 22); spring('ly', S.light[1], dt, 22);
      cur.build += (t.build - cur.build) * (t.build ? Math.min(1, dt * 9) : 1);
      /* progress */
      if (s === 'scan' && S.running && !S.hold) { const c = P.uCover.value, slow = c > .44 && c < .52; slowNow = slow; P.uCover.value = Math.min(S.limit, c + dt * (slow ? .03 : .1)); cb.cover && cb.cover(P.uCover.value, slow); if (P.uCover.value >= S.limit) { S.running = false; cb.scanned && cb.scanned(); } }
      if (s === 'build' && !S.hold && P.uBuild.value < 1) { P.uBuild.value = Math.min(1, P.uBuild.value + dt * .125); cb.build && cb.build(P.uBuild.value); if (P.uBuild.value >= 1) cb.built && cb.built(); }
      if (S.home && !drag) { const e = Math.exp(-dt * 7); cur.ox *= e; cur.oz *= e; yaw = -.42 + (yaw + .42) * e; if (Math.abs(cur.ox) + Math.abs(cur.oz) + Math.abs(yaw + .42) < .01) S.home = false; }
      /* yaw */
      if (s === 'scan') { const to = P.uCover.value * TAU; let d = ((to - yaw + Math.PI) % TAU + TAU) % TAU - Math.PI; yaw += d * Math.min(1, dt * 7); yv = 0; }
      else if (!drag) { yaw += yv * dt; yv *= Math.exp(-dt * 2.6); pd *= Math.exp(-dt * 3.5); const rest = { studio: S.tool === 'measure' ? .34 : null, spaces: S.plan ? 0 : null, review: .42, export: -.5 }[s]; if (rest !== undefined && rest !== null) yaw += (rest - yaw) * Math.min(1, dt * 5); else if (!(calm && calm.matches)) { if (s === 'build') yaw = -.42 - Math.pow(1 - P.uBuild.value, 2) * 4.2; else if (s !== 'room' && s !== 'spaces' && Math.abs(yv) < .12) yaw += (Math.sin(now * .35) * .28 + (s === 'spaces' ? -.6 : -.42) - yaw) * Math.min(1, dt * .9); } }
      /* objects */
      const act = shown(), lib = s === 'library';
      const unit = (k) => k === 'carafe' ? .86 : k === 'room' ? .9 : 1;
      Object.entries(objs).forEach(([k, o]) => {
        let ts = k === act ? 1 : 0, tx = 0, tz = 0; const li = list.indexOf(k);
        if (lib && li >= 0) { let off = li - cur.car; off = ((off + 1.5) % 3 + 3) % 3 - 1.5; const a = Math.abs(off); ts = 1 - Math.min(1, a) * .34; tx = off * 1.32; tz = -a * 1.5; o.x = tx; o.z = tz; o.s += (ts - o.s) * Math.min(1, dt * 9); }
        else if (s === 'scan' && li >= 0 && k !== act) { const first = list.filter((n) => n !== act)[0] === k; tx = first ? -.62 : .66; tz = first ? -1.75 : -1.5; o.x += (tx - o.x) * Math.min(1, dt * 7); o.z += (tz - o.z) * Math.min(1, dt * 7); o.s += (.92 - o.s) * Math.min(1, dt * 9); }
        else { o.x += (0 - o.x) * Math.min(1, dt * 8); o.z += (0 - o.z) * Math.min(1, dt * 8); o.s += (ts - o.s) * Math.min(1, dt * (ts ? 8 : 12)); if (calm && calm.matches) o.s = ts; }
        const near = s === 'scan' && k !== act; o.fade += ((near && (S.running || P.uCover.value > 0) ? 0 : 1) - o.fade) * Math.min(1, dt * 3.2); if (!near) o.fade = 1; o.own.uFade.value = o.fade > .985 ? 1 : o.fade; o.own.uHot.value += ((k === act ? 1 : .1) - o.own.uHot.value) * Math.min(1, dt * 6);
        o.holder.visible = o.s > .015 && o.fade > .02; const sc = cur.scale * o.s * unit(k); o.holder.scale.setScalar(Math.max(.001, sc));
        o.holder.position.set(o.x + (k === act ? cur.ox : 0), cur.table > .01 ? (HALF[k] * sc) * cur.table : 0, o.z + (k === act ? cur.oz : 0));
        o.holder.rotation.y = near ? .5 : yaw + (k === 'room' ? -.62 * (S.plan ? 0 : 1) : 0) - (lib ? o.x * .35 : 0);
      });
      world.position.set(0, cur.y, 0); world.rotation.set(cur.pitch + pd + py * .05, px * .06, 0);
      const C = objs[act], sc = C.holder.scale.x;
      table.visible = bk.visible = cur.table > .01; table.material.opacity = bk.material.opacity = clamp(cur.table, 0, 1); table.position.y = -.002;
      ring.visible = cur.ring > .01; ring.material.uniforms.uA.value = clamp(cur.ring, 0, 1); ring.position.y = .012; ring.scale.setScalar(.88); ring.rotation.y = yaw;
      blob.visible = cur.blob > .02 && !(s === 'spaces' && S.plan); blob.material.opacity = cur.blob * .6; blob.position.set(C.holder.position.x, -HALF[act] * sc - .06, C.holder.position.z); blob.scale.setScalar(act === 'carafe' ? 1.7 * sc : 2.5 * sc); blob.scale.y *= act === 'camera' ? 1.15 : 1.2;
      /* points and clipping */
      P.uTime.value = now; P.uScan.value = clamp(cur.scan, 0, 1); P.uBuildAmt.value = cur.build; P.uGap.value = clamp(cur.gap, 0, 1); list.forEach((k) => { objs[k].pts.visible = k === act && (cur.scan > .02 || cur.build > .02 || cur.gap > .02); });
      grid.visible = cur.grid > .02 && !!CM[act]; grid.material.uniforms.uA.value = clamp(cur.grid, 0, 1); grid.material.uniforms.uS.value = CM[act] || .1; grid.position.set(C.holder.position.x, -HALF[act] * sc - .004, C.holder.position.z); grid.scale.setScalar(sc); grid.rotation.z = yaw;
      scene.fog.color.setRGB(.047, .034, .028).lerp(fogMono, clamp(cur.mono, 0, 1)); U.uMono.value = clamp(cur.mono, 0, 1); U.uDots.value = clamp(cur.mono, 0, 1) * (P.uCover.value >= S.limit ? .3 : 1); U.uWave.value = ((now * 1.5) % 7) - 1;
      world.updateMatrixWorld(true); const M = C.holder.matrixWorld, up = s === 'build', hf = HALF[act];
      const cy = up ? -hf - .08 + clamp((P.uBuild.value * 1.45 - .3) / 1.0, 0, 1) * (hf * 2 + .18) : -hf - .04 + cur.crop * hf * 1.7;
      nrm.set(0, up ? -1 : 1, 0).transformDirection(M); v3.set(0, cy, 0).applyMatrix4(M); if (up || cur.crop > .004) clip.setFromNormalAndCoplanarPoint(nrm, v3); else clip.set(nrm.set(0, 1, 0), 99);
      /* light */
      U.uDim.value = cur.dim; if (s === 'launch') { if (calm && calm.matches) beam = .1; else { beam += dt * .62; if (beam > 1.7) beam = -1.7; } U.uBeam.value = beam; U.uBeamAmt.value += (1.25 - U.uBeamAmt.value) * Math.min(1, dt * 3); } else U.uBeamAmt.value *= Math.exp(-dt * 5);
      const lx = s === 'studio' ? cur.lx : .72, ly = s === 'studio' ? cur.ly : .22; key.position.set((lx - .5) * 12, (.46 - ly) * 13 + 1.2, 4.2); key.intensity = s === 'studio' ? 3.6 : 2.2; if (cur.table > .5) { key.position.set(2.6, 5.4, 1.2); key.intensity = 2.6; }
      lineMat.opacity = clamp(cur.lines, 0, 1) * .95; list.forEach((k) => { objs[k].lines.visible = cur.lines > .02 && k === act; });
      if (cb.frame) { const labs = (MK[act] || MK.camera).map((l) => { v3.set((l[0] + l[3]) / 2, (l[1] + l[4]) / 2, (l[2] + l[5]) / 2).applyMatrix4(M).project(cam); return [(v3.x + 1) / 2 * W, (1 - v3.y) / 2 * H]; }); cb.frame({ labels: labs, lines: clamp(cur.lines, 0, 1), light: [cur.lx, cur.ly], beam: (() => { v3.set(beam, cur.y, .6).project(cam); return (v3.x + 1) / 2 * W; })() }); }
      /* outline: mask the target, then trace its real silhouette */
      if (s === 'scan') {
        if (traced !== act) { traced = act; trace = 0; flash = 0; cb.locked && cb.locked(false); }
        if (trace < 1) { trace = calm && calm.matches ? 1 : Math.min(1, trace + dt * .8); if (trace >= 1) { flash = 1; cb.locked && cb.locked(true); } }
      } else traced = '';
      flash *= Math.exp(-dt * 3); cur.warn += ((S.running && slowNow ? 1 : 0) - cur.warn) * Math.min(1, dt * 8);
      const outline = cur.mono > .05;
      if (outline) {
        const hide = [table, bk, ring, blob, grid, C.pts, lines_(act)].concat(Object.keys(objs).filter((k) => k !== act).map((k) => objs[k].holder)).filter((o) => o && o.visible);
        hide.forEach((o) => { o.visible = false; }); scene.overrideMaterial = white; R.setRenderTarget(rt); R.setClearColor(0, 1); R.clear(); R.render(scene, cam); R.setClearColor(0, 0); R.setRenderTarget(null); scene.overrideMaterial = null; hide.forEach((o) => { o.visible = true; });
        v3.set(0, 0, 0).applyMatrix4(M).project(cam); O.uC.value.set((v3.x + 1) / 2, (v3.y + 1) / 2); O.uT.value = trace; O.uA.value = clamp(cur.mono, 0, 1); O.uFl.value = flash; O.uW.value = cur.warn;
      }
      R.render(scene, cam);
      if (outline) { R.autoClear = false; R.render(oScene, oCam); R.autoClear = true; }
    }
    function loop(ms) { if (dead) return; raf = requestAnimationFrame(loop); const now = ms / 1000, dt = clamp(now - (last || now), 0, .05); last = now; step(dt, now); }
    raf = requestAnimationFrame(loop);
    return {
      state: S, P,
      set(o) { const was = S.screen; Object.assign(S, o); if (o.screen === 'build' && was !== 'build') P.uBuild.value = 0; if (o.finish) setFinish(o.finish); },
      cover(v) { P.uCover.value = v; }, setBuild(v) { P.uBuild.value = v; },
      down(x, y) { S.home = false; drag = { x, y, sx: x, t: performance.now() }; yv = 0; },
      move(x, y) { if (!drag) return; const dx = x - drag.x, dy = y - drag.y, dt = Math.max(8, performance.now() - drag.t) / 1000; if (S.screen === 'room') { cur.ox = clamp(cur.ox + dx * .0058, -.75, .75); cur.oz = clamp(cur.oz + dy * .011, -1.3, 1); } else if (S.screen !== 'scan' && S.screen !== 'library' && !(S.screen === 'spaces' && S.plan)) { yaw += dx * .011; yv = clamp(.6 * yv + .4 * dx * .011 / dt, -7, 7); pd = clamp(pd + dy * .006, -.5, .6); } Object.assign(drag, { x, y, t: performance.now() }); },
      up(x) { const d = drag; drag = null; if (d && S.screen === 'library' && Math.abs(x - d.sx) > 36) return x < d.sx ? 1 : -1; return 0; },
      pick(x, y) { let best = -1, bd = 105; list.forEach((k, i) => { const o = objs[k]; if (!o.holder.visible) return; v3.set(0, 0, 0).applyMatrix4(o.holder.matrixWorld).project(cam); const d = Math.hypot((v3.x + 1) / 2 * W - x, (1 - v3.y) / 2 * H - y); if (d < bd) { bd = d; best = i; } }); return best; },
      tilt(x, y) { px = x; py = y; },
      spin(d) { S.home = false; yv = d * 2.4; },
      turn(d) { S.home = false; yaw += d; },
      home() { yv = 0; yaw = ((yaw + .42 + Math.PI) % TAU + TAU) % TAU - Math.PI - .42; S.home = true; },
      jump(sec) { cancelAnimationFrame(raf); for (let i = 0; i < sec * 30; i++) step(1 / 30, (last += 1 / 30)); },
      destroy() { dead = true; cancelAnimationFrame(raf); R.dispose(); pm.dispose(); }
    };
  }
  window.ScanStage = { create };
})();
