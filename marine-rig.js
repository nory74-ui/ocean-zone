import * as THREE from 'three';
import { mergeGeometries } from 'three/addons/utils/BufferGeometryUtils.js';

const clamp = THREE.MathUtils.clamp;
const lerp = THREE.MathUtils.lerp;
const s01 = (a, b, x) => {
  const v = clamp((x - a) / (b - a || 1e-6), 0, 1);
  return v * v * (3 - 2 * v);
};

// ---------------------------------------------------------------- Geometry & SkinnedMesh helpers
function toNonIndexedClean(raw) {
  const g = raw.index ? raw.toNonIndexed() : raw.clone();
  if (!g.hasAttribute('normal')) g.computeVertexNormals();
  return g;
}

function prepSkinnedGeo(rawGeo, skinFn, colorFn = null, uvFn = null) {
  const g = toNonIndexedClean(rawGeo);
  const pos = g.attributes.position;
  const n = pos.count;
  if (!g.hasAttribute('uv') || uvFn) {
    const uvs = new Float32Array(n * 2);
    const oldUv = g.attributes.uv;
    for (let i = 0; i < n; i++) {
      if (uvFn) {
        const [u, v] = uvFn(pos.getX(i), pos.getY(i), pos.getZ(i), oldUv ? oldUv.getX(i) : 0.5, oldUv ? oldUv.getY(i) : 0.5);
        uvs[i * 2] = u; uvs[i * 2 + 1] = v;
      } else {
        uvs[i * 2] = 0.5; uvs[i * 2 + 1] = 0.5;
      }
    }
    g.setAttribute('uv', new THREE.BufferAttribute(uvs, 2));
  }
  const cols = new Float32Array(n * 3);
  const si = new Uint16Array(n * 4);
  const sw = new Float32Array(n * 4);
  const uv = g.attributes.uv;
  const tmpC = new THREE.Color();
  for (let i = 0; i < n; i++) {
    const x = pos.getX(i), y = pos.getY(i), z = pos.getZ(i);
    const u = uv.getX(i), v = uv.getY(i);
    if (colorFn) {
      colorFn(x, y, z, u, v, tmpC);
      cols[i * 3] = tmpC.r; cols[i * 3 + 1] = tmpC.g; cols[i * 3 + 2] = tmpC.b;
    } else {
      cols[i * 3] = 1; cols[i * 3 + 1] = 1; cols[i * 3 + 2] = 1;
    }
    const [b0, w0, b1 = 0, w1 = 0, b2 = 0, w2 = 0, b3 = 0, w3 = 0] = skinFn(x, y, z, u, v);
    const sum = (w0 + w1 + w2 + w3) || 1.0;
    si[i * 4] = b0; si[i * 4 + 1] = b1; si[i * 4 + 2] = b2; si[i * 4 + 3] = b3;
    sw[i * 4] = w0 / sum; sw[i * 4 + 1] = w1 / sum; sw[i * 4 + 2] = w2 / sum; sw[i * 4 + 3] = w3 / sum;
  }
  g.setAttribute('color', new THREE.BufferAttribute(cols, 3));
  g.setAttribute('skinIndex', new THREE.Uint16BufferAttribute(si, 4));
  g.setAttribute('skinWeight', new THREE.BufferAttribute(sw, 4));
  // Ensure consistent attribute key order for mergeGeometries
  for (const k of Object.keys(g.attributes)) {
    if (k !== 'position' && k !== 'normal' && k !== 'uv' && k !== 'color' && k !== 'skinIndex' && k !== 'skinWeight') {
      g.deleteAttribute(k);
    }
  }
  return g;
}

function prepRigidGeo(rawGeo, colorFn = null, uvFn = null) {
  const g = toNonIndexedClean(rawGeo);
  const pos = g.attributes.position;
  const n = pos.count;
  if (!g.hasAttribute('uv') || uvFn) {
    const uvs = new Float32Array(n * 2);
    const oldUv = g.attributes.uv;
    for (let i = 0; i < n; i++) {
      if (uvFn) {
        const [u, v] = uvFn(pos.getX(i), pos.getY(i), pos.getZ(i), oldUv ? oldUv.getX(i) : 0.5, oldUv ? oldUv.getY(i) : 0.5);
        uvs[i * 2] = u; uvs[i * 2 + 1] = v;
      } else {
        uvs[i * 2] = 0.5; uvs[i * 2 + 1] = 0.5;
      }
    }
    g.setAttribute('uv', new THREE.BufferAttribute(uvs, 2));
  }
  const cols = new Float32Array(n * 3);
  const uv = g.attributes.uv;
  const tmpC = new THREE.Color();
  for (let i = 0; i < n; i++) {
    if (colorFn) {
      colorFn(pos.getX(i), pos.getY(i), pos.getZ(i), uv.getX(i), uv.getY(i), tmpC);
      cols[i * 3] = tmpC.r; cols[i * 3 + 1] = tmpC.g; cols[i * 3 + 2] = tmpC.b;
    } else {
      cols[i * 3] = 1; cols[i * 3 + 1] = 1; cols[i * 3 + 2] = 1;
    }
  }
  g.setAttribute('color', new THREE.BufferAttribute(cols, 3));
  for (const k of Object.keys(g.attributes)) {
    if (k !== 'position' && k !== 'normal' && k !== 'uv' && k !== 'color') g.deleteAttribute(k);
  }
  return g;
}

// Build a smooth lofted 3D elliptical tube along ring points [{ cx, cy, cz, rx, ry }]
function buildLoftedTube(rings, radialSegs = 14, capStart = true, capEnd = true) {
  const nRings = rings.length;
  const pos = [], uvs = [], idx = [];
  for (let ir = 0; ir < nRings; ir++) {
    const { cx, cy, cz, rx, ry } = rings[ir];
    const u = ir / Math.max(1, nRings - 1);
    for (let ia = 0; ia <= radialSegs; ia++) {
      const th = (ia / radialSegs) * Math.PI * 2;
      pos.push(cx + Math.cos(th) * rx, cy + Math.sin(th) * ry, cz);
      uvs.push(u, ia / radialSegs);
    }
  }
  const forward = rings[nRings - 1].cz >= rings[0].cz;
  const stride = radialSegs + 1;
  for (let ir = 0; ir < nRings - 1; ir++) {
    for (let ia = 0; ia < radialSegs; ia++) {
      const a = ir * stride + ia;
      const b = a + 1;
      const c = a + stride;
      const d = c + 1;
      if (forward) idx.push(a, b, c, b, d, c);
      else idx.push(a, c, b, b, c, d);
    }
  }
  if (capStart) {
    const cIdx = pos.length / 3;
    const r0 = rings[0];
    pos.push(r0.cx, r0.cy, r0.cz);
    uvs.push(0, 0.5);
    for (let ia = 0; ia < radialSegs; ia++) {
      if (forward) idx.push(cIdx, ia + 1, ia);
      else idx.push(cIdx, ia, ia + 1);
    }
  }
  if (capEnd) {
    const cIdx = pos.length / 3;
    const rn = rings[nRings - 1];
    const base = (nRings - 1) * stride;
    pos.push(rn.cx, rn.cy, rn.cz);
    uvs.push(1, 0.5);
    for (let ia = 0; ia < radialSegs; ia++) {
      if (forward) idx.push(cIdx, base + ia, base + ia + 1);
      else idx.push(cIdx, base + ia + 1, base + ia);
    }
  }
  const g = new THREE.BufferGeometry();
  g.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3));
  g.setAttribute('uv', new THREE.Float32BufferAttribute(uvs, 2));
  g.setIndex(idx);
  g.computeVertexNormals();
  return g;
}

// ---------------------------------------------------------------- Rig Engine Factory
export function createMarineRig(env) {
  const {
    scene, T, SUN_DIR, SURF, CAUSTIC_GLSL, ABSORB_GLSL, scatterFn,
    floorH, rand, R, useFog = false,
    causticsTint = [0.42, 0.84, 0.86],
    bounceTint = [0.16, 0.42, 0.46],
    ambientTint = [0.40, 0.66, 0.72],
    depthDecay = 0.022,
  } = env;

  const vecFmt = a => `vec3(${a[0].toFixed(3)}, ${a[1].toFixed(3)}, ${a[2].toFixed(3)})`;
  const CAU_V3 = vecFmt(causticsTint);
  const BNC_V3 = vecFmt(bounceTint);
  const AMB_V3 = vecFmt(ambientTint);

  function sampleRockSurface(cx, cz, radius, minHeightAboveFloor, minNormalY, rayHeight, surfaceAt, fallbackRocks, outPos, outNrm) {
    for (let t = 0; t < 160; t++) {
      const a = R(0, 6.28), r = Math.sqrt(rand()) * radius;
      const x = cx + Math.cos(a) * r, z = cz + Math.sin(a) * r;
      if (rayHeight(x, z) - floorH(x, z) > minHeightAboveFloor) {
        surfaceAt(x, z, outPos, outNrm);
        if (outNrm.y >= minNormalY) return true;
      }
    }
    if (fallbackRocks && fallbackRocks.length) {
      const rk = fallbackRocks[Math.floor(rand() * fallbackRocks.length)];
      const x = rk.x + R(-0.36, 0.36) * rk.sx, z = rk.z + R(-0.36, 0.36) * rk.sz;
      surfaceAt(x, z, outPos, outNrm);
      return true;
    }
    surfaceAt(cx, cz, outPos, outNrm);
    return false;
  }

  // Patched MeshStandardMaterial supporting SkinnedMesh & articulated Group meshes with true underwater optics
  function makeSkinnedUnderwaterMat({
    key, map = null, roughness = 0.42, metalness = 0.04, envMapIntensity = 0.55,
    side = THREE.FrontSide, rimCol = null, rimStrength = 0.22, hasChroma = false,
  }) {
    const mat = new THREE.MeshStandardMaterial({
      map,
      vertexColors: true,
      roughness,
      metalness,
      envMapIntensity,
      side,
      fog: Boolean(useFog),
    });
    const chromaU = hasChroma ? { value: 0.5 } : null;
    mat.userData.chromaUniform = chromaU;
    mat.customProgramCacheKey = () => `${key}_${useFog ? 'f1' : 'f0'}`;
    mat.onBeforeCompile = shader => {
      shader.uniforms.uTime = T;
      shader.uniforms.uSun = { value: SUN_DIR };
      shader.uniforms.uSurf = { value: SURF };
      if (chromaU) shader.uniforms.uChroma = chromaU;

      shader.vertexShader = shader.vertexShader
        .replace('#include <common>', `#include <common>
          varying vec3 vWorldPos;
          varying vec3 vWorldN;
          varying vec2 vSkelUv;`)
        .replace('#include <project_vertex>', `#include <project_vertex>
          vec4 skWp = vec4(transformed, 1.0);
          #ifdef USE_INSTANCING
            skWp = instanceMatrix * skWp;
          #endif
          vWorldPos = (modelMatrix * skWp).xyz;
          vec3 skWn = objectNormal;
          #ifdef USE_INSTANCING
            skWn = mat3(instanceMatrix) * skWn;
          #endif
          vWorldN = normalize(mat3(modelMatrix) * skWn);
          #ifdef USE_UV
            vSkelUv = uv;
          #else
            vSkelUv = vec2(0.5);
          #endif`);

      const rimCode = rimCol ? `
        vec3 skV = normalize(cameraPosition - vWorldPos);
        float skFres = pow(1.0 - clamp(abs(dot(uwN, skV)), 0.0, 1.0), 2.5);
        outgoingLight += diffuseColor.rgb * ${vecFmt(rimCol)} * skFres * ${rimStrength.toFixed(2)} * depthFac;` : '';

      const chromaCode = hasChroma ? `
        float cWave = 0.5 + 0.5 * sin(uTime * 2.1 + vSkelUv.x * 11.0 - vSkelUv.y * 8.0);
        diffuseColor.rgb = mix(diffuseColor.rgb, diffuseColor.rgb * vec3(1.16, 0.88, 0.80) + vec3(0.03, 0.01, 0.0), cWave * 0.36 * uChroma);` : '';

      shader.fragmentShader = shader.fragmentShader
        .replace('#include <common>', `#include <common>
          uniform float uTime, uSurf;
          uniform vec3 uSun;
          ${hasChroma ? 'uniform float uChroma;' : ''}
          varying vec3 vWorldPos;
          varying vec3 vWorldN;
          varying vec2 vSkelUv;
          ${CAUSTIC_GLSL}
          ${ABSORB_GLSL}`)
        .replace('#include <color_fragment>', `#include <color_fragment>
          ${chromaCode}`)
        .replace('#include <opaque_fragment>', `
          vec3 uwN = normalize(vWorldN);
          float depthFac = exp(-max(uSurf - vWorldPos.y, 0.0) * ${depthDecay.toFixed(4)});
          float sunFace = smoothstep(-0.18, 0.65, uwN.y);
          if (sunFace > 0.01 && depthFac > 0.04) {
            vec2 cuv = vWorldPos.xz * 0.065 + uSun.xz * (uSurf - vWorldPos.y) * 0.025;
            vec3 caRgb = causticRGB(cuv, uTime * 0.46);
            outgoingLight += diffuseColor.rgb * ${CAU_V3} * caRgb * sunFace * depthFac * 0.46;
          }
          outgoingLight += diffuseColor.rgb * ${BNC_V3} * max(-uwN.y, 0.0) * depthFac * 0.36;
          ${rimCode}
          outgoingLight = ${scatterFn}(outgoingLight, vWorldPos, cameraPosition, uSun);
          #include <opaque_fragment>`);
    };
    return mat;
  }

  // ================================================================ RIG 1: 360° 7-BONE FK VOLUMETRIC FISH
  const GAIT_PRESETS = {
    thunniform: {
      w: [0.03, 0.02, 0.05, 0.16, 0.44, 0.80, 1.00],
      turn: [0.18, 0.05, 0.0, 0.10, 0.25, 0.42, 0.62],
      pecGain: 0.72, lag: 0.85,
    },
    carangiform: {
      w: [0.06, 0.03, 0.12, 0.30, 0.62, 0.88, 1.00],
      turn: [0.22, 0.06, 0.0, 0.14, 0.32, 0.52, 0.72],
      pecGain: 0.95, lag: 0.88,
    },
    subcarangiform: {
      w: [0.10, 0.05, 0.22, 0.46, 0.74, 0.92, 1.00],
      turn: [0.24, 0.08, 0.0, 0.18, 0.38, 0.58, 0.78],
      pecGain: 1.15, lag: 0.92,
    },
    labriform: {
      w: [0.04, 0.02, 0.08, 0.18, 0.38, 0.64, 0.85],
      turn: [0.22, 0.06, 0.0, 0.16, 0.36, 0.56, 0.75],
      pecGain: 1.65, lag: 0.85,
    },
    lumpfish: {
      w: [0.02, 0.01, 0.04, 0.10, 0.26, 0.52, 0.78],
      turn: [0.12, 0.03, 0.0, 0.08, 0.20, 0.35, 0.50],
      pecGain: 1.85, lag: 0.78,
    },
    anguilliform: {
      w: [0.14, 0.22, 0.42, 0.64, 0.82, 0.94, 1.00],
      turn: [0.28, 0.08, 0.0, 0.22, 0.46, 0.70, 0.92],
      pecGain: 0.65, lag: 1.18,
    },
  };

  function sampleArr(arr, u) {
    const f = clamp(u, 0, 1) * (arr.length - 1);
    const i0 = Math.floor(f), i1 = Math.min(i0 + 1, arr.length - 1);
    return lerp(arr[i0], arr[i1], f - i0);
  }

  function getFishBoneZ(skel) {
    const p = skel.pedU, h = skel.headU;
    return [
      h - 0.5,
      lerp(p, h, 0.78) - 0.5,
      lerp(p, h, 0.52) - 0.5,
      lerp(p, h, 0.26) - 0.5,
      p - 0.5,
      p * 0.52 - 0.5,
      p * 0.14 - 0.5,
    ];
  }

  function buildRiggedFishGeo(skel, detail = 'high') {
    const { aspect, pedU, headU, thickness, silBot, silTop, bodyBot, bodyTop } = skel;
    const PRESETS = {
      high: { segU: 26, segTh: 16, dU: 20, dV: 4, aU: 18, aV: 4, cU: 8, cV: 8, pU: 5, pV: 4 },
      med:  { segU: 20, segTh: 12, dU: 14, dV: 3, aU: 12, aV: 3, cU: 6, cV: 7, pU: 4, pV: 3 },
      low:  { segU: 14, segTh: 10, dU: 10, dV: 2, aU: 8,  aV: 2, cU: 5, cV: 6, pU: 3, pV: 3 },
    };
    const cfg = PRESETS[detail] || PRESETS.high;
    const boneZ = getFishBoneZ(skel);
    const computeBW = z => {
      if (z >= boneZ[0]) return [0, 0, 1, 0];
      if (z <= boneZ[6]) return [6, 6, 1, 0];
      for (let k = 0; k < 6; k++) {
        if (z <= boneZ[k] && z >= boneZ[k + 1]) {
          const w1 = s01(boneZ[k], boneZ[k + 1], z);
          return [k, k + 1, 1 - w1, w1];
        }
      }
      return [3, 4, 0.5, 0.5];
    };

    const avgMidSpan = (() => {
      let s = 0, c = 0;
      for (let i = 0; i < bodyBot.length; i++) {
        const u = i / (bodyBot.length - 1);
        if (u >= pedU + 0.05 && u <= 0.88) { s += bodyTop[i] - bodyBot[i]; c++; }
      }
      return Math.max(0.12, s / (c || 1));
    })();

    const wHalfAt = u => {
      if (u <= pedU) return 0.008 * thickness;
      const tU = clamp((u - pedU) / (0.985 - pedU), 0, 1);
      const envW = Math.sin(Math.pow(tU, 0.56) * Math.PI);
      const hRel = clamp((sampleArr(bodyTop, u) - sampleArr(bodyBot, u)) / avgMidSpan, 0.25, 1.3);
      return thickness * 0.5 * envW * lerp(0.55, 1.15, hRel * 0.72);
    };

    // Part A (Opaque FrontSide Volumetric Body) vs Parts B/C (DoubleSide Semi-Transparent Fins)
    const posB = [], nrmB = [], uvsB = [], bonesB = [], partB = [], idxB = [];
    const posF = [], nrmF = [], uvsF = [], bonesF = [], partF = [], pivF = [], idxF = [];
    const pushVB = (x, y, z, nx, ny, nz, u, v, bi, p4) => {
      posB.push(x, y, z); nrmB.push(nx, ny, nz); uvsB.push(u, v);
      bonesB.push(bi[0], bi[1], bi[2], bi[3]); partB.push(p4[0], p4[1], p4[2], p4[3]);
    };
    const pushVF = (x, y, z, nx, ny, nz, u, v, bi, p4, pv) => {
      posF.push(x, y, z); nrmF.push(nx, ny, nz); uvsF.push(u, v);
      bonesF.push(bi[0], bi[1], bi[2], bi[3]); partF.push(p4[0], p4[1], p4[2], p4[3]);
      pivF.push(pv[0], pv[1], pv[2]);
    };

    // Part A: Watertight 360-degree volumetric trunk from pedU -> 0.985
    const { segU, segTh } = cfg;
    const nv = new THREE.Vector3();
    for (let iu = 0; iu <= segU; iu++) {
      const t = iu / segU;
      const u = lerp(pedU, 0.985, t);
      const z = u - 0.5;
      const bB = sampleArr(bodyBot, u), bT = sampleArr(bodyTop, u);
      const vMid = 0.5 * (bB + bT);
      const vHalf = Math.max(0.012, 0.5 * (bT - bB));
      const yMid = (vMid - 0.5) * aspect;
      const yHalf = vHalf * aspect;
      const wHalf = Math.max(iu === 0 || iu === segU ? 0.002 : 0.006, wHalfAt(u));
      const bw = computeBW(z);
      const gillZone = s01(headU - 0.05, headU - 0.01, u) * s01(headU + 0.08, headU + 0.03, u);

      for (let ia = 0; ia <= segTh; ia++) {
        const th = (ia / segTh) * Math.PI * 2;
        const c = Math.cos(th), s = Math.sin(th);
        const x = wHalf * c * (1.0 - 0.12 * s);
        const y = yMid + yHalf * s;
        const uClamp = clamp(u, pedU + 0.006, 0.96);
        const bb2 = sampleArr(bodyBot, uClamp), bt2 = sampleArr(bodyTop, uClamp);
        const vm2 = 0.5 * (bb2 + bt2), vh2 = Math.max(0.008, 0.5 * (bt2 - bb2));
        const vTex = clamp(vm2 + vh2 * 0.90 * s, bb2 + 0.006, bt2 - 0.006);
        const gillMask = gillZone * s01(-0.6, -0.1, s) * s01(0.45, 0.05, s);
        nv.set(c / Math.max(wHalf, 0.02), s / Math.max(yHalf, 0.02), (t - 0.5) * 0.6).normalize();
        pushVB(x, y, z, nv.x, nv.y, nv.z, uClamp, vTex, bw, [0, 0, Math.sign(c) || 1, gillMask]);
      }
    }
    const strideA = segTh + 1;
    for (let iu = 0; iu < segU; iu++) {
      for (let ia = 0; ia < segTh; ia++) {
        const a = iu * strideA + ia;
        const b = a + 1, c = a + strideA, d = c + 1;
        idxB.push(a, b, c, b, d, c);
      }
    }
    // Close snout & peduncle caps cleanly
    const cRearIdx = posB.length / 3;
    const uR = pedU, bBR = sampleArr(bodyBot, uR), bTR = sampleArr(bodyTop, uR);
    pushVB(0, (0.5 * (bBR + bTR) - 0.5) * aspect, uR - 0.5, 0, 0, -1, pedU + 0.01, 0.5 * (bBR + bTR), computeBW(uR - 0.5), [0, 0, 0, 0]);
    for (let ia = 0; ia < segTh; ia++) idxB.push(cRearIdx, ia + 1, ia);
    const cFrontIdx = posB.length / 3;
    const uF = 0.985, bBF = sampleArr(bodyBot, uF), bTF = sampleArr(bodyTop, uF);
    const baseF = segU * strideA;
    pushVB(0, (0.5 * (bBF + bTF) - 0.5) * aspect, uF - 0.5, 0, 0, 1, 0.96, 0.5 * (bBF + bTF), computeBW(uF - 0.5), [0, 0, 0, 0]);
    for (let ia = 0; ia < segTh; ia++) idxB.push(cFrontIdx, baseF + ia, baseF + ia + 1);

    // Part B1: Dorsal & Anal fin strips
    const addMedianFin = (u0, u1, nxSeg, nySeg, isTop, partCode) => {
      const vBase = posF.length / 3;
      for (let iy = 0; iy <= nySeg; iy++) {
        const fy = iy / nySeg;
        for (let ix = 0; ix <= nxSeg; ix++) {
          const u = lerp(u0, u1, ix / nxSeg);
          const z = u - 0.5;
          const bB = sampleArr(bodyBot, u), bT = sampleArr(bodyTop, u);
          const sB = sampleArr(silBot, u), sT = sampleArr(silTop, u);
          const v = isTop
            ? lerp(bT - 0.025, sT + 0.015, fy)
            : lerp(bB + 0.025, sB - 0.015, fy);
          const y = (v - 0.5) * aspect;
          pushVF(0, y, z, 1, 0, 0, clamp(u, 0, 1), clamp(v, 0, 1), computeBW(z), [partCode, u * 12.0 + (isTop ? 0 : 1.5), 0, fy], [0, 0, 0]);
        }
      }
      const st = nxSeg + 1;
      for (let iy = 0; iy < nySeg; iy++) {
        for (let ix = 0; ix < nxSeg; ix++) {
          const a = vBase + iy * st + ix;
          const b = a + 1, c = a + st, d = c + 1;
          idxF.push(a, c, b, b, c, d);
        }
      }
    };
    addMedianFin(pedU, 0.93, cfg.dU, cfg.dV, true, 1.0);
    addMedianFin(pedU, 0.87, cfg.aU, cfg.aV, false, 1.0);

    // Part B2: Caudal (tail) fin fan skinned across B4 -> B5 -> B6
    {
      const nx = cfg.cU, ny = cfg.cV;
      const vBase = posF.length / 3;
      for (let iy = 0; iy <= ny; iy++) {
        const fy = iy / ny;
        for (let ix = 0; ix <= nx; ix++) {
          const fx = ix / nx;
          const u = lerp(0.0, pedU + 0.045, fx);
          const z = u - 0.5;
          const sB = sampleArr(silBot, u), sT = sampleArr(silTop, u);
          const v = lerp(sB - 0.014, sT + 0.014, fy);
          const y = (v - 0.5) * aspect;
          pushVF(0, y, z, 1, 0, 0, clamp(u, 0, 1), clamp(v, 0, 1), computeBW(z), [0.5, 0, 0, 1 - fx], [0, 0, 0]);
        }
      }
      const st = nx + 1;
      for (let iy = 0; iy < ny; iy++) {
        for (let ix = 0; ix < nx; ix++) {
          const a = vBase + iy * st + ix;
          const b = a + 1, c = a + st, d = c + 1;
          idxF.push(a, c, b, b, c, d);
        }
      }
    }

    // Part C: True 3D Shoulder-Jointed Left & Right Pectoral Fins anchored onto rounded 3D body wall
    {
      const segPU = cfg.pU, segPV = cfg.pV;
      const uPec = headU - 0.03;
      const bBP = sampleArr(bodyBot, uPec), bTP = sampleArr(bodyTop, uPec);
      const vMidP = 0.5 * (bBP + bTP), vHalfP = 0.5 * (bTP - bBP);
      const vPec = vMidP - 0.14 * vHalfP;
      const xWall = wHalfAt(uPec) * 0.94;
      const bw = computeBW(uPec - 0.5);
      for (let s = 0; s < 2; s++) {
        const sign = s === 0 ? 1 : -1;
        const pBase = posF.length / 3;
        const pivPt = [sign * xWall, (vPec - 0.5) * aspect, uPec - 0.5];
        for (let ipv = 0; ipv <= segPV; ipv++) {
          const py = (ipv / segPV) * 2 - 1;
          for (let ipu = 0; ipu <= segPU; ipu++) {
            const px = ipu / segPU;
            const dv = (0.022 + 0.048 * Math.sin(px * Math.PI * 0.78)) * Math.sqrt(Math.max(0.14, 1 - Math.pow(px * 0.5, 2)));
            const uFin = uPec - px * 0.145 * (0.74 + 0.26 * Math.cos(py * Math.PI * 0.5)) + py * 0.010 * px;
            const vFin = vPec - px * 0.020 + py * dv;
            const camber = Math.sin(px * Math.PI) * 0.012 * aspect;
            const x = sign * (xWall + px * 0.095 * aspect + camber);
            const y = (vFin - 0.5) * aspect;
            const z = uFin - 0.5;
            const radial = Math.hypot((px - 0.38) / 0.68, py);
            pushVF(x, y, z, sign * 0.94, py * 0.20, 0.26, clamp(uFin, 0, 1), clamp(vFin, 0, 1), bw, [2.0, radial, sign, px], pivPt);
          }
        }
        const st = segPU + 1;
        for (let ipv = 0; ipv < segPV; ipv++) {
          for (let ipu = 0; ipu < segPU; ipu++) {
            const a = pBase + ipv * st + ipu;
            const b = a + 1, c = a + st, d = c + 1;
            if (sign > 0) idxF.push(a, b, c, b, d, c);
            else idxF.push(a, c, b, b, c, d);
          }
        }
      }
    }

    const finalizeGeo = (pA, nA, uvA, bA, ptA, iA, pvA = null) => {
      const g = new THREE.BufferGeometry();
      g.setAttribute('position', new THREE.Float32BufferAttribute(pA, 3));
      g.setAttribute('normal', new THREE.Float32BufferAttribute(nA, 3));
      g.setAttribute('uv', new THREE.Float32BufferAttribute(uvA, 2));
      g.setAttribute('aBone', new THREE.Float32BufferAttribute(bA, 4));
      g.setAttribute('aPart', new THREE.Float32BufferAttribute(ptA, 4));
      if (pvA) g.setAttribute('aPivot', new THREE.Float32BufferAttribute(pvA, 3));
      g.setIndex(iA);
      return g;
    };
    return {
      bodyGeo: finalizeGeo(posB, nrmB, uvsB, bonesB, partB, idxB),
      finGeo: finalizeGeo(posF, nrmF, uvsF, bonesF, partF, idxF, pivF),
    };
  }

  function createRiggedFishMat(tex, skel, { spec = 0.32, isBody = false, biolumMode = 0, biolumCol = [0.42, 0.88, 1.0] } = {}) {
    const preset = GAIT_PRESETS[skel.gait] || GAIT_PRESETS.carangiform;
    const boneZ = getFishBoneZ(skel);
    const isAng = skel.gait === 'anguilliform';
    const baseUniforms = {
      uTime: T, uMap: { value: tex }, uSun: { value: SUN_DIR }, uSurf: { value: SURF }, uSpec: { value: spec },
      uBoneZ: { value: boneZ }, uGaitW: { value: preset.w }, uTurnW: { value: preset.turn },
      uBiolumMode: { value: biolumMode }, uBiolumCol: { value: new THREE.Vector3(...biolumCol) },
    };
    const uniforms = useFog ? { ...THREE.UniformsUtils.clone(THREE.UniformsLib.fog), ...baseUniforms } : baseUniforms;

    const vertBodyDeform = isBody ? `
          // 鰓蓋 (オペルクラム) のリズミカルな呼吸フレア
          if (aPart.x < 0.25 && aPart.w > 0.005) {
            float gill = 0.5 + 0.5 * sin(uTime * 2.5 + aPhase * 6.28318);
            p.x += aPart.z * gill * 0.022 * aPart.w;
          }` : `
          // 背鰭・臀鰭の軟条進行波
          if (aPart.x > 0.75 && aPart.x < 1.25) {
            float finW = sin(aSwimPhase * 1.35 - aPart.y);
            p.x += finW * 0.030 * aPart.w;
          }
          // 独立肩関節 (aPivot) まわりの 3D 胸鰭ローイング＋ターン片側制動
          if (aPart.x > 1.5) {
            float pSign = aPart.z;
            float tip01 = aPart.w;
            float turnBrake = clamp(-aTurnCurv * pSign, -0.35, 1.0);
            float scullAng = sin(aPecPhase + pSign * 0.25) * (0.42 * ${preset.pecGain.toFixed(2)}) + turnBrake * 0.45 + 0.14;
            float pitchAng = cos(aPecPhase + pSign * 0.25) * 0.26;
            vec3 rel = p - aPivot;
            float cp = cos(pitchAng), sp = sin(pitchAng);
            rel = vec3(rel.x, rel.y * cp - rel.z * sp, rel.y * sp + rel.z * cp);
            nLocal = vec3(nLocal.x, nLocal.y * cp - nLocal.z * sp, nLocal.y * sp + nLocal.z * cp);
            float cy = cos(pSign * scullAng), sy = sin(pSign * scullAng);
            rel = vec3(rel.x * cy + rel.z * sy, rel.y, -rel.x * sy + rel.z * cy);
            nLocal = vec3(nLocal.x * cy + nLocal.z * sy, nLocal.y, -nLocal.x * sy + nLocal.z * cy);
            p = aPivot + rel * mix(1.0, 1.08, tip01 * clamp(turnBrake, 0.0, 1.0));
          }`;

    const fragAlphaBlock = isBody ? `
          float alpha = 1.0;` : `
          float alpha;
          if (vPart.x > 1.5) {
            alpha = smoothstep(0.14, 0.56, texel.a) * smoothstep(1.02, 0.42, vPart.y) * smoothstep(0.0, 0.18, vPart.w) * 0.78;
          } else {
            alpha = smoothstep(0.16, 0.62, texel.a);
          }
          if (alpha < 0.10) discard;`;

    return new THREE.ShaderMaterial({
      side: isBody ? THREE.FrontSide : THREE.DoubleSide,
      fog: Boolean(useFog),
      alphaToCoverage: !isBody,
      uniforms,
      vertexShader: `attribute vec2 aInstStatic; attribute vec4 aInstAnim;
        attribute vec4 aBone; attribute vec4 aPart; ${isBody ? '' : 'attribute vec3 aPivot;'}
        uniform float uTime;
        uniform float uBoneZ[7];
        uniform float uGaitW[7];
        uniform float uTurnW[7];
        varying vec2 vUv; varying vec3 vWorld; varying vec3 vN; varying vec3 vTan; varying float vTint; varying vec4 vPart;
        ${useFog ? '#include <fog_pars_vertex>' : ''}
        void getBoneState(int idx, float bx[7], float bzp[7], float ba[7], out float bZ, out float bX, out float bZp, out float bA){
          if (idx == 0)      { bZ = uBoneZ[0]; bX = bx[0]; bZp = bzp[0]; bA = ba[0]; }
          else if (idx == 1) { bZ = uBoneZ[1]; bX = bx[1]; bZp = bzp[1]; bA = ba[1]; }
          else if (idx == 2) { bZ = uBoneZ[2]; bX = bx[2]; bZp = bzp[2]; bA = ba[2]; }
          else if (idx == 3) { bZ = uBoneZ[3]; bX = bx[3]; bZp = bzp[3]; bA = ba[3]; }
          else if (idx == 4) { bZ = uBoneZ[4]; bX = bx[4]; bZp = bzp[4]; bA = ba[4]; }
          else if (idx == 5) { bZ = uBoneZ[5]; bX = bx[5]; bZp = bzp[5]; bA = ba[5]; }
          else               { bZ = uBoneZ[6]; bX = bx[6]; bZp = bzp[6]; bA = ba[6]; }
        }
        void applyBone(vec3 q, float bZ, float bX, float bZp, float bA, out vec3 outP, out vec3 outN, vec3 nIn){
          float dz = q.z - bZ;
          float c = cos(bA), s = sin(bA);
          outP = vec3(bX + q.x * c + dz * s, q.y, bZp - q.x * s + dz * c);
          outN = vec3(nIn.x * c + nIn.z * s, nIn.y, -nIn.x * s + nIn.z * c);
        }
        void main(){
          vUv = uv; vTint = aInstStatic.y; vPart = aPart;
          float aPhase = aInstStatic.x;
          float aSwimPhase = aInstAnim.x;
          float aSwimAmp = aInstAnim.y;
          float aTurnCurv = aInstAnim.z;
          float aPecPhase = aInstAnim.w;
          vec3 p = position;
          vec3 nLocal = normal;
          ${vertBodyDeform}

          // 7ボーン剛体連結 FK 脊椎 (B1 重心基準 -> B0 頭部 / B2..B6 尾柄・尾鰭)
          float bx[7]; float bzp[7]; float ba[7];
          ba[1] = 0.0; bx[1] = 0.0; bzp[1] = uBoneZ[1];
          float w0 = sin(aSwimPhase + 0.65) * uGaitW[0] * aSwimAmp + aTurnCurv * uTurnW[0];
          ba[0] = clamp(w0 * 0.36, -0.55, 0.55);
          float len01 = uBoneZ[0] - uBoneZ[1];
          bx[0] = bx[1] + sin(ba[0] * 0.5) * len01;
          bzp[0] = bzp[1] + cos(ba[0] * 0.5) * len01;

          for (int k = 2; k <= 6; k++) {
            float lag = float(k - 1) * ${preset.lag.toFixed(2)};
            float sw = sin(aSwimPhase - lag) * uGaitW[k] * aSwimAmp;
            float tr = aTurnCurv * uTurnW[k];
            ba[k] = clamp((sw + tr) * ${isAng ? '0.62' : '0.52'}, -0.95, 0.95);
            float dZ = uBoneZ[k - 1] - uBoneZ[k];
            float midA = 0.5 * (ba[k - 1] + ba[k]);
            bx[k] = bx[k - 1] - sin(midA) * dZ;
            bzp[k] = bzp[k - 1] - cos(midA) * dZ;
          }

          int i0 = int(clamp(floor(aBone.x + 0.5), 0.0, 6.0));
          int i1 = int(clamp(floor(aBone.y + 0.5), 0.0, 6.0));
          float bw0 = aBone.z;
          float bw1 = aBone.w;
          float bZ0, bX0, bZp0, bA0, bZ1, bX1, bZp1, bA1;
          getBoneState(i0, bx, bzp, ba, bZ0, bX0, bZp0, bA0);
          getBoneState(i1, bx, bzp, ba, bZ1, bX1, bZp1, bA1);
          vec3 p0, n0, p1, n1;
          applyBone(p, bZ0, bX0, bZp0, bA0, p0, n0, nLocal);
          applyBone(p, bZ1, bX1, bZp1, bA1, p1, n1, nLocal);
          p = p0 * bw0 + p1 * bw1;
          nLocal = normalize(n0 * bw0 + n1 * bw1);

          vec4 wp = modelMatrix * instanceMatrix * vec4(p, 1.0);
          vWorld = wp.xyz;
          vN = normalize(mat3(modelMatrix) * mat3(instanceMatrix) * nLocal);
          float tanAng = bA0 * bw0 + bA1 * bw1;
          vTan = normalize(mat3(modelMatrix) * mat3(instanceMatrix) * vec3(sin(tanAng), 0.0, cos(tanAng)));
          vec4 mvPosition = viewMatrix * wp;
          gl_Position = projectionMatrix * mvPosition;
          ${useFog ? '#include <fog_vertex>' : ''}
        }`,
      fragmentShader: `uniform sampler2D uMap; uniform float uTime, uSurf, uSpec, uBiolumMode; uniform vec3 uSun, uBiolumCol;
        varying vec2 vUv; varying vec3 vWorld; varying vec3 vN; varying vec3 vTan; varying float vTint; varying vec4 vPart;
        ${useFog ? '#include <fog_pars_fragment>' : ''}
        ${CAUSTIC_GLSL}
        ${ABSORB_GLSL}
        void main(){
          vec4 texel = texture2D(uMap, vUv);
          ${fragAlphaBlock}

          float eps = 0.0022;
          float lC = dot(texel.rgb, vec3(0.3, 0.59, 0.11));
          float lX = dot(texture2D(uMap, vUv + vec2(eps, 0.0)).rgb, vec3(0.3, 0.59, 0.11));
          float lY = dot(texture2D(uMap, vUv + vec2(0.0, eps)).rgb, vec3(0.3, 0.59, 0.11));
          vec3 n = normalize(vN);
          ${isBody ? '' : 'if (!gl_FrontFacing) n = -n;'}
          n = normalize(n + vec3(0.0, (lC - lY) * 0.55, (lC - lX) * 0.55));

          vec3 V = normalize(cameraPosition - vWorld);
          float diff = clamp(dot(n, uSun) * 0.62 + 0.38, 0.0, 1.0);
          float skyWrap = 0.5 + 0.5 * n.y;
          float depthFac = exp(-max(uSurf - vWorld.y, 0.0) * ${depthDecay.toFixed(4)});
          vec3 col = texel.rgb * (0.94 + vTint * 0.12);
          vec3 bounceCol = ${BNC_V3} * max(-n.y, 0.0) * (0.55 + 0.45 * depthFac);
          vec3 lit = col * (${AMB_V3} * (0.56 + 0.44 * skyWrap) + vec3(0.88, 1.0, 1.0) * diff * 0.88 * depthFac + bounceCol);

          float sunFace = smoothstep(-0.18, 0.65, n.y);
          if (sunFace > 0.01 && depthFac > 0.04) {
            vec3 ca = causticRGB(vWorld.xz * 0.065, uTime * 0.46);
            lit += col * ${CAU_V3} * ca * sunFace * depthFac * 0.44;
          }

          ${isBody ? '' : `
          float finBack = pow(clamp(dot(-V, uSun), 0.0, 1.0), 2.2);
          lit += col * vec3(0.85, 0.96, 1.0) * finBack * 0.36 * depthFac;`}

          vec3 H = normalize(uSun + V);
          float ndh = max(dot(n, H), 0.0);
          float fres = pow(1.0 - max(dot(n, V), 0.0), 3.0);
          vec3 tAxis = normalize(vTan);
          float anisoBand = pow(clamp(1.0 - dot(tAxis, H) * dot(tAxis, H), 0.0, 1.0), 3.5);
          float scaleGlint = pow(ndh, 14.0) * anisoBand * (0.30 + uSpec * 1.15) * depthFac;
          float clearcoatSpec = pow(ndh, 88.0) * 1.05 * mix(0.35, 1.0, diff) * (0.35 + uSpec) * depthFac;
          lit += vec3(0.72, 0.96, 1.0) * (scaleGlint * 0.72 + clearcoatSpec * (0.65 + 0.55 * fres));

          if (uBiolumMode > 0.5 && uBiolumMode < 1.5) {
            // ハダカイワシ：腹側発光器(photophore)の青白明滅
            float bellyMask = smoothstep(0.46, 0.24, vUv.y) * smoothstep(0.18, 0.34, vUv.x) * smoothstep(0.86, 0.72, vUv.x);
            float cyanDots = smoothstep(0.05, 0.28, texel.b - texel.r * 0.65) * smoothstep(0.32, 0.72, texel.b);
            float pulse = 0.65 + 0.35 * sin(uTime * 2.8 + vTint * 18.0 + vUv.x * 16.0);
            lit += uBiolumCol * bellyMask * cyanDots * pulse * 1.45;
          } else if (uBiolumMode > 1.5) {
            // チョウチンアンコウ：頭部前方上部の提灯エスカ発光
            float lureArea = smoothstep(0.68, 0.80, vUv.x) * smoothstep(0.54, 0.68, vUv.y);
            float lum = dot(texel.rgb, vec3(0.3, 0.59, 0.11));
            float glowMask = lureArea * smoothstep(0.46, 0.82, lum);
            float lurePulse = 0.82 + 0.28 * sin(uTime * 2.2 + vTint * 12.0);
            lit += uBiolumCol * glowMask * lurePulse * 2.2;
          }

          lit = ${scatterFn}(lit, vWorld, cameraPosition, uSun);
          gl_FragColor = vec4(lit, ${isBody ? '1.0' : 'clamp(alpha, 0.0, 1.0)'});
          ${useFog ? '#include <fog_fragment>' : ''}
        }`
    });
  }

  class RiggedSchool {
    constructor({
      skel, tex, count, scale, scaleVar = 0.24, spec = 0.32, spread = [3, 1, 3],
      path = null, speed = 1, wiggle = 9, amp = 0.55, lag = 1.5, wob = 0.35,
      stationary = false, stationaryMode = null, places = null,
      biolumMode = 0, biolumCol = [0.42, 0.88, 1.0],
    }) {
      const detail = (scale >= 0.45 || count <= 12) ? 'high' : (count >= 40 && scale < 0.45) ? 'low' : 'med';
      const { bodyGeo, finGeo } = buildRiggedFishGeo(skel, detail);
      this.bodyGeo = bodyGeo;
      this.finGeo = finGeo;
      this.bodyMat = createRiggedFishMat(tex, skel, { spec, isBody: true, biolumMode, biolumCol });
      this.finMat = createRiggedFishMat(tex, skel, { spec, isBody: false, biolumMode, biolumCol });
      this.bodyMesh = new THREE.InstancedMesh(bodyGeo, this.bodyMat, count);
      this.finMesh = new THREE.InstancedMesh(finGeo, this.finMat, count);
      this.finMesh.instanceMatrix = this.bodyMesh.instanceMatrix;
      this.bodyMesh.frustumCulled = false;
      this.finMesh.frustumCulled = false;
      this.mesh = this.bodyMesh;
      this.skel = skel;
      this.path = path;
      this.speed = speed;
      this.wobAmp = wob;
      this.stationary = stationary;
      this.stationaryMode = stationaryMode || (stationary ? 'anemoneDart' : null);
      this.baseWiggle = wiggle;
      this.baseAmp = amp;
      this.fish = [];

      const statArr = new Float32Array(count * 2);
      const animArr = new Float32Array(count * 4);
      const g = () => (rand() + rand() + rand() - 1.5) / 1.5;

      for (let i = 0; i < count; i++) {
        const s = scale * (1 + R(-0.5, 0.5) * scaleVar);
        statArr[i * 2] = rand();
        statArr[i * 2 + 1] = R(-1, 1);
        animArr[i * 4] = R(0, 6.28);
        animArr[i * 4 + 1] = 0.7;
        animArr[i * 4 + 2] = 0;
        animArr[i * 4 + 3] = R(0, 6.28);

        if (this.stationary && places) {
          const item = places[i % places.length];
          const isSpotObj = !item.isVector3 && ('x' in item) && ('ry' in item);
          if (this.stationaryMode === 'rockPerch' || isSpotObj) {
            const sp = isSpotObj
              ? new THREE.Vector3(item.x, item.y, item.z)
              : item.clone().add(new THREE.Vector3(R(-0.2, 0.2), 0.08, R(-0.2, 0.2)));
            this.fish.push({
              perchA: sp, ry: isSpotObj ? item.ry : R(0, 6.28), rx: isSpotObj ? item.rx : R(-0.14, 0.08),
              hoverPhase: R(0, 6.28), swimPhase: R(0, 6.28), pecPhase: R(0, 6.28), livePos: sp.clone(), s,
            });
          } else if (this.stationaryMode === 'suctionHop') {
            const pl = places[i < 6 ? (i % 3) : (i % places.length)];
            const perchA = pl.clone().add(new THREE.Vector3(R(-0.26, 0.26), R(0.05, 0.18), R(-0.26, 0.26)));
            const pl2 = places[(i + 1 + Math.floor(rand() * 3)) % places.length];
            let perchB;
            if (pl2 && pl2.distanceTo(perchA) >= 0.45 && pl2.distanceTo(perchA) <= 1.65) {
              perchB = pl2.clone().add(new THREE.Vector3(R(-0.22, 0.22), R(0.05, 0.18), R(-0.22, 0.22)));
            } else {
              const ha = R(0, 6.28), hr = R(0.55, 1.10);
              perchB = perchA.clone().add(new THREE.Vector3(Math.cos(ha) * hr, R(-0.05, 0.12), Math.sin(ha) * hr));
            }
            this.fish.push({
              perchA, perchB, yawA: R(0, 6.28), yawB: R(0, 6.28),
              fullCycle: R(13.0, 19.5), cycOff: rand(), hoverPhase: R(0, 6.28),
              swimPhase: R(0, 6.28), pecPhase: R(0, 6.28), livePos: perchA.clone(), s,
            });
          } else {
            // anemoneDart (kakurekumanomi 等)
            const pl = places[i < 6 ? (i % 3) : (i % places.length)];
            const home = pl.clone().add(new THREE.Vector3(R(-0.26, 0.26), R(0.08, 0.28), R(-0.26, 0.26)));
            this.fish.push({
              perchA: home, ry: R(0, 6.28), hoverPhase: R(0, 6.28),
              swimPhase: R(0, 6.28), pecPhase: R(0, 6.28), livePos: home.clone(), s,
            });
          }
        } else {
          this.fish.push({
            off: new THREE.Vector3(g() * spread[0], g() * spread[1], g() * spread[2]),
            lag: R(0, lag), wp: R(0, 6.28), wf: R(0.28, 0.72), s,
            tau: 0, initialized: false, prevT: -1,
            burstDur: R(4.2, 7.2), burstOff: rand(),
            swimPhase: R(0, 6.28), pecPhase: R(0, 6.28), swimAmp: 0.7, turnCurv: 0,
            dir: new THREE.Vector3(1, 0, 0), livePos: new THREE.Vector3(),
          });
        }
      }

      const statAttr = new THREE.InstancedBufferAttribute(statArr, 2);
      this.animAttr = new THREE.InstancedBufferAttribute(animArr, 4);
      this.bodyGeo.setAttribute('aInstStatic', statAttr);
      this.bodyGeo.setAttribute('aInstAnim', this.animAttr);
      this.finGeo.setAttribute('aInstStatic', statAttr);
      this.finGeo.setAttribute('aInstAnim', this.animAttr);
      scene.add(this.bodyMesh, this.finMesh);
      this.prevT = -1;
      this._tmpA = new THREE.Vector3();
      this._tmpB = new THREE.Vector3();
      this._tmpC = new THREE.Vector3();
      this._dNext = new THREE.Vector3();
      this._left = new THREE.Vector3();
      this._up = new THREE.Vector3(0, 1, 0);
      this._dummy = new THREE.Object3D();
    }

    pos(f, tVal, out) {
      this.path(tVal * this.speed - f.lag, out);
      const br = 1 + 0.16 * Math.sin(tVal * 0.22 + f.wp);
      out.addScaledVector(f.off, br);
      out.x += Math.sin(tVal * f.wf + f.wp) * this.wobAmp;
      out.y += Math.sin(tVal * f.wf * 1.25 + f.wp * 2) * this.wobAmp * 0.45;
      out.z += Math.cos(tVal * f.wf * 0.9 + f.wp) * this.wobAmp;
      out.y = Math.min(SURF - 3.6, Math.max(out.y, floorH(out.x, out.z) + 0.55 + f.s * 0.35));
      return out;
    }

    update(t) {
      const dt = this.prevT < 0 ? 0.016 : Math.min(Math.max(t - this.prevT, 0), 0.1);
      this.prevT = t;
      const dm = this._dummy;
      const animArr = this.animAttr.array;

      if (this.stationary) {
        this.fish.forEach((f, i) => {
          let ampNow = 0.22, swRate = this.baseWiggle * 0.45, pecRate = 5.5, tCurv = 0;
          if (this.stationaryMode === 'rockPerch') {
            dm.position.set(f.perchA.x, f.perchA.y + Math.sin(t * 1.6 + f.hoverPhase) * 0.008, f.perchA.z);
            dm.rotation.set(f.rx + Math.sin(t * 1.5 + f.hoverPhase) * 0.03, f.ry + Math.sin(t * 0.4 + f.hoverPhase) * 0.10, 0);
            ampNow = 0.14; swRate = 2.6; pecRate = 3.2;
          } else if (this.stationaryMode === 'suctionHop') {
            const u = (t / f.fullCycle + f.cycOff) % 1.0;
            let px, py, pz, ry, pTilt = 0;
            if (u < 0.38 || (u >= 0.50 && u < 0.88)) {
              const p = u < 0.38 ? f.perchA : f.perchB;
              const yBase = u < 0.38 ? f.yawA : f.yawB;
              px = p.x; py = p.y + Math.sin(t * 1.8 + f.hoverPhase) * 0.012; pz = p.z;
              ry = yBase + Math.sin(t * 0.45 + f.hoverPhase) * 0.14;
              ampNow = 0.18; swRate = 3.2; pecRate = 4.6;
            } else {
              const isGo = u < 0.50;
              const pStart = isGo ? f.perchA : f.perchB, pEnd = isGo ? f.perchB : f.perchA;
              const h = (u - (isGo ? 0.38 : 0.88)) / 0.12;
              const ease = s01(0, 1, h);
              px = lerp(pStart.x, pEnd.x, ease) + Math.sin(t * 14.0 + f.hoverPhase) * 0.025 * Math.sin(ease * Math.PI);
              py = lerp(pStart.y, pEnd.y, ease) + Math.sin(ease * Math.PI) * 0.26;
              pz = lerp(pStart.z, pEnd.z, ease);
              ry = Math.atan2(pEnd.x - pStart.x, pEnd.z - pStart.z);
              pTilt = -Math.cos(ease * Math.PI) * 0.32;
              ampNow = 0.72; swRate = this.baseWiggle * 1.35; pecRate = 10.5;
            }
            dm.position.set(px, py, pz);
            dm.rotation.set(pTilt, ry, 0);
          } else {
            // anemoneDart
            const ang = f.ry + Math.sin(t * 0.95 + f.hoverPhase) * 0.55;
            dm.position.set(
              f.perchA.x + Math.cos(t * 1.15 + f.hoverPhase) * 0.16,
              f.perchA.y + Math.sin(t * 1.65 + f.hoverPhase) * 0.08,
              f.perchA.z + Math.sin(t * 1.15 + f.hoverPhase) * 0.16
            );
            dm.rotation.set(Math.sin(t * 1.4 + f.hoverPhase) * 0.10, ang, 0);
            tCurv = Math.cos(t * 0.95 + f.hoverPhase) * 0.38;
            ampNow = 0.45; swRate = this.baseWiggle * 0.95; pecRate = 7.8;
          }
          f.swimPhase += dt * swRate;
          f.pecPhase += dt * pecRate;
          dm.scale.setScalar(f.s);
          dm.updateMatrix();
          this.mesh.setMatrixAt(i, dm.matrix);
          f.livePos.copy(dm.position);
          const b4 = i * 4;
          animArr[b4] = f.swimPhase; animArr[b4 + 1] = ampNow; animArr[b4 + 2] = tCurv; animArr[b4 + 3] = f.pecPhase;
        });
      } else {
        const isLab = this.skel.gait === 'labriform';
        const isThu = this.skel.gait === 'thunniform';
        const ampGain = this.skel.gait === 'anguilliform' ? 1.15 : (isLab ? 0.48 : 0.78);
        this.fish.forEach((f, i) => {
          if (!f.initialized) { f.tau = t; f.initialized = true; }
          const bU = (t / f.burstDur + f.burstOff) % 1.0;
          const isBurst = bU < (isThu ? 0.58 : 0.46);
          const speedMult = isBurst ? (isThu ? 1.18 : 1.14) : (isThu ? 0.86 : 0.88);
          f.tau += dt * speedMult;

          const targetAmp = isBurst ? 1.05 * ampGain : 0.34 * ampGain;
          f.swimAmp += (targetAmp - f.swimAmp) * (1 - Math.exp(-dt * 4.5));
          f.swimPhase += dt * this.baseWiggle * (isBurst ? 1.25 : 0.52);
          f.pecPhase += dt * (isLab ? 7.8 : (isBurst ? 3.5 : 5.6));

          this.pos(f, f.tau, this._tmpA);
          this.pos(f, f.tau + 0.14, this._tmpB);
          this.pos(f, f.tau + 0.28, this._tmpC);
          this._dNext.subVectors(this._tmpC, this._tmpB);
          this._tmpB.sub(this._tmpA);
          if (this._tmpB.lengthSq() > 1e-8) {
            this._tmpB.normalize();
            f.dir.lerp(this._tmpB, 1 - Math.exp(-dt * 7.5)).normalize();
          }
          if (this._dNext.lengthSq() > 1e-8) {
            this._dNext.normalize().sub(f.dir);
            this._left.crossVectors(this._up, f.dir).normalize();
            const rawCurv = clamp(this._left.dot(this._dNext) * 9.0, -1.0, 1.0);
            f.turnCurv += (rawCurv - f.turnCurv) * (1 - Math.exp(-dt * 5.0));
          }

          dm.position.copy(this._tmpA);
          dm.lookAt(this._tmpC.copy(this._tmpA).add(f.dir));
          dm.rotateZ(-f.turnCurv * 0.26);
          dm.scale.setScalar(f.s);
          dm.updateMatrix();
          this.mesh.setMatrixAt(i, dm.matrix);
          f.livePos.copy(this._tmpA);

          const b4 = i * 4;
          animArr[b4] = f.swimPhase; animArr[b4 + 1] = f.swimAmp; animArr[b4 + 2] = f.turnCurv; animArr[b4 + 3] = f.pecPhase;
        });
      }

      this.animAttr.needsUpdate = true;
      this.mesh.instanceMatrix.needsUpdate = true;
    }

    anchor(out) {
      return out.copy(this.fish[0].livePos);
    }
  }

  // ================================================================ RIG 2: 3D ARTICULATED KING CRAB + ANALYTICAL 2-BONE IK
  function solveCrabLegIK(hx, hy, hz, fx, fy, fz, L1, L2) {
    const dx = fx - hx, dy = fy - hy, dz = fz - hz;
    const rHoriz = Math.max(Math.hypot(dx, dz), 0.02);
    const ux = dx / rHoriz, uz = dz / rHoriz;
    const minD = Math.abs(L1 - L2) + 0.012;
    const maxD = (L1 + L2) - 0.012;
    const d = clamp(Math.hypot(rHoriz, dy), minD, maxD);
    const baseElev = Math.atan2(dy, rHoriz);
    const cosA = clamp((L1 * L1 + d * d - L2 * L2) / (2 * L1 * d), -1, 1);
    const elev1 = baseElev + Math.acos(cosA); // arch knee UPWARD (+Y)
    const dir1 = new THREE.Vector3(ux * Math.cos(elev1), Math.sin(elev1), uz * Math.cos(elev1)).normalize();
    const kx = hx + dir1.x * L1, ky = hy + dir1.y * L1, kz = hz + dir1.z * L1;
    const dir2 = new THREE.Vector3(fx - kx, fy - ky, fz - kz);
    if (dir2.lengthSq() > 1e-8) dir2.normalize(); else dir2.set(ux, -1, uz).normalize();
    return { dir1, dir2 };
  }

  function createRiggedHanasakiCrabs(crabTex, profile, rayHeight, surfaceAt, deepRocks) {
    // 1. 3D Sculpted Spiny Carapace geometry (projected onto hanasakigani.png carapace region u in [0.27..0.60], v in [0.30..0.70])
    const caraRaw = new THREE.IcosahedronGeometry(0.19, 3);
    const cp = caraRaw.attributes.position;
    for (let i = 0; i < cp.count; i++) {
      let x = cp.getX(i), y = cp.getY(i), z = cp.getZ(i);
      const r = Math.hypot(x, z);
      const ang = Math.atan2(x, z);
      // Hanasakigani pentagonal heart-shaped dome + cardiac/gastric ridges
      const frontTaper = 1.0 - 0.16 * smoothZ(z);
      x *= 1.12 * frontTaper;
      z *= 0.96;
      if (y > 0) {
        const dorsalLobe = 0.025 * Math.cos(ang * 3.0) * smoothstepJS(0.03, 0.16, r);
        y = y * 0.42 + 0.015 + dorsalLobe;
      } else {
        y = y * 0.18 - 0.008;
      }
      cp.setXYZ(i, x, y, z);
    }
    function smoothZ(z) { return clamp((z + 0.18) / 0.36, 0, 1); }
    function smoothstepJS(a, b, x) { return s01(a, b, x); }
    caraRaw.computeVertexNormals();

    const caraParts = [prepRigidGeo(caraRaw, null, (x, y, z) => [
      clamp(0.435 + z * 0.85, 0.275, 0.595),
      clamp(0.50 + x * 0.88, 0.305, 0.695),
    ])];

    // Add 28 sharp marginal & dorsal conical spines around carapace
    const cTip = new THREE.Color(0xc42e10), cBase = new THREE.Color(0xd93a14);
    for (let sp = 0; sp < 28; sp++) {
      const cone = new THREE.ConeGeometry(0.011, sp < 16 ? 0.036 : 0.026, 6);
      cone.translate(0, 0.016, 0);
      if (sp < 16) {
        const a = (sp / 16) * Math.PI * 2;
        if (Math.abs(a) < 0.22) continue; // skip rostrum opening
        cone.rotateZ(-Math.sin(a) * 1.15);
        cone.rotateX(Math.cos(a) * 1.15);
        cone.translate(Math.sin(a) * 0.195, 0.018, Math.cos(a) * 0.165);
      } else {
        const a = ((sp - 16) / 12) * Math.PI * 2 + 0.2;
        const rr = 0.06 + (sp % 3) * 0.035;
        cone.rotateZ(-Math.sin(a) * 0.25);
        cone.rotateX(Math.cos(a) * 0.25);
        cone.translate(Math.sin(a) * rr, 0.068 - rr * 0.18, Math.cos(a) * rr * 0.85);
      }
      caraParts.push(prepRigidGeo(cone, (_x, y, _z, _u, _v, c) => c.copy(y > 0.055 ? cTip : cBase), () => [0.44, 0.50]));
    }
    // 2 Stalked Eyes & Rostrum
    for (const sgn of [-1, 1]) {
      const eye = new THREE.SphereGeometry(0.014, 8, 6);
      eye.translate(sgn * 0.032, 0.048, 0.165);
      caraParts.push(prepRigidGeo(eye, (_x, _y, _z, _u, _v, c) => c.setHex(0x161214), () => [0.64, 0.52]));
    }
    const caraGeo = mergeGeometries(caraParts);

    // 2. Shared Crab Limb Segment Geometries (oriented +Z 0 -> L)
    const mkSegGeo = (r0, r1, L, nSpines, isTip = false) => {
      const tube = new THREE.CylinderGeometry(r1, r0, L, 10, 4);
      tube.rotateX(Math.PI / 2);
      tube.translate(0, 0, L * 0.5);
      const parts = [prepRigidGeo(tube, (_x, _y, z, _u, _v, c) => {
        if (isTip && z > L * 0.72) c.setHex(0x28100a);
        else c.setHex(0xffffff);
      }, (_x, y, z) => [
        clamp(0.45 + (z / L) * 0.34, 0.30, 0.82),
        y > 0 ? 0.72 : 0.28,
      ])];
      for (let k = 0; k < nSpines; k++) {
        const sp = new THREE.ConeGeometry(0.009, 0.028, 5);
        sp.translate(0, 0.014, 0);
        sp.rotateZ((k % 2 === 0 ? 1 : -1) * 0.55);
        sp.rotateX(0.35);
        sp.translate((k % 2 === 0 ? 1 : -1) * r0 * 0.75, r0 * 0.55, L * ((k + 1) / (nSpines + 1)));
        parts.push(prepRigidGeo(sp, (_x, _y, _z, _u, _v, c) => c.setHex(0xdf3d14), () => [0.46, 0.72]));
      }
      return mergeGeometries(parts);
    };
    const L1 = 0.28, L2 = 0.36;
    const merusGeo = mkSegGeo(0.032, 0.026, L1, 5, false);
    const lowerLegGeo = mkSegGeo(0.025, 0.008, L2, 6, true);
    const clawArmGeo = mkSegGeo(0.034, 0.028, 0.17, 3, false);
    const palmGeo = (() => {
      const g = new THREE.BoxGeometry(0.044, 0.056, 0.13);
      g.translate(0, 0, 0.065);
      return prepRigidGeo(g, (_x, _y, z, _u, _v, c) => c.setHex(z > 0.10 ? 0xf2c8a8 : 0xffaa88), (_x, _y, z) => [
        clamp(0.74 + (z / 0.13) * 0.20, 0.70, 0.96), 0.62,
      ]);
    })();
    const dactylGeo = (() => {
      const g = new THREE.ConeGeometry(0.016, 0.088, 6);
      g.rotateX(Math.PI / 2);
      g.translate(0, 0.016, 0.044);
      return prepRigidGeo(g, (_x, _y, z, _u, _v, c) => c.setHex(z > 0.07 ? 0x22100a : 0xffccb0), () => [0.90, 0.62]);
    })();
    const antGeo = (() => {
      const g = new THREE.CylinderGeometry(0.002, 0.004, 0.18, 5);
      g.rotateX(Math.PI / 2);
      g.translate(0, 0, 0.09);
      return prepRigidGeo(g, (_x, _y, _z, _u, _v, c) => c.setHex(0xe85b28), () => [0.68, 0.50]);
    })();

    const crabMat = makeSkinnedUnderwaterMat({
      key: 'okh_crab_3d', map: crabTex, roughness: 0.44, metalness: 0.06, envMapIntensity: 0.55,
      rimCol: [0.95, 0.42, 0.18], rimStrength: 0.20,
    });

    function pickNextWaypoint(origin, prevPos, rMin, rMax) {
      const cPos = new THREE.Vector3(), cNrm = new THREE.Vector3();
      const rPos = new THREE.Vector3(), rNrm = new THREE.Vector3();
      for (let t = 0; t < 40; t++) {
        const a = R(0, 6.283), r = R(rMin, rMax);
        const wx = origin.x + Math.cos(a) * r, wz = origin.z + Math.sin(a) * r;
        if (rayHeight(wx, wz) - floorH(wx, wz) <= 0.10) continue;
        surfaceAt(wx, wz, cPos, cNrm);
        if (cNrm.y < 0.48 || Math.abs(cPos.y - prevPos.y) > 0.55) continue;
        const mx = (prevPos.x + wx) * 0.5, mz = (prevPos.z + wz) * 0.5;
        surfaceAt(mx, mz, rPos, rNrm);
        if (rNrm.y < 0.46 || Math.abs(rPos.y - prevPos.y) > 0.48) continue;
        return cPos.clone();
      }
      return null;
    }

    const legConfigs = []; // 6 walking legs: 3 left (+X), 3 right (-X)
    const hipAngles = [0.42, 0.0, -0.46]; // front, middle, rear spread
    const hipZOff = [0.06, -0.02, -0.10];
    for (let side = 0; side < 2; side++) {
      const sgn = side === 0 ? 1 : -1;
      for (let p = 0; p < 3; p++) {
        legConfigs.push({
          side: sgn,
          pairIdx: p,
          tripod: (side + p) % 2, // Group 0 vs Group 1 alternating tripod!
          hx: sgn * 0.145, hy: 0.02, hz: hipZOff[p],
          restFootX: sgn * (0.40 - p * 0.02),
          restFootZ: hipZOff[p] + Math.sin(hipAngles[p]) * 0.34,
        });
      }
    }

    const N = 12;
    const caraIM = new THREE.InstancedMesh(caraGeo, crabMat, N);
    const antIM = new THREE.InstancedMesh(antGeo, crabMat, N * 2);
    const clawArmIM = new THREE.InstancedMesh(clawArmGeo, crabMat, N * 2);
    const palmIM = new THREE.InstancedMesh(palmGeo, crabMat, N * 2);
    const dactylIM = new THREE.InstancedMesh(dactylGeo, crabMat, N * 2);
    const merusIM = new THREE.InstancedMesh(merusGeo, crabMat, N * 6);
    const lowerLegIM = new THREE.InstancedMesh(lowerLegGeo, crabMat, N * 6);
    const allCrabIM = [caraIM, antIM, clawArmIM, palmIM, dactylIM, merusIM, lowerLegIM];
    allCrabIM.forEach(im => { im.frustumCulled = false; });
    scene.add(...allCrabIM);

    const crabs = [];
    const rPos = new THREE.Vector3(), rNrm = new THREE.Vector3();
    for (let i = 0; i < N; i++) {
      if (i < 3) sampleRockSurface(13.2, -1.8, 2.2, 0.16, 0.58, rayHeight, surfaceAt, deepRocks, rPos, rNrm);
      else if (i < 8) sampleRockSurface(11.5, -3.5, 6.2, 0.16, 0.56, rayHeight, surfaceAt, deepRocks, rPos, rNrm);
      else sampleRockSurface(-11.5, 6.5, 8.5, 0.16, 0.58, rayHeight, surfaceAt, deepRocks, rPos, rNrm);

      const w0 = rPos.clone();
      const w1 = pickNextWaypoint(w0, w0, 0.55, 1.35) || pickNextWaypoint(w0, w0, 0.28, 0.55) || w0.clone();
      const w2 = pickNextWaypoint(w0, w1, 0.55, 1.35) || pickNextWaypoint(w0, w1, 0.28, 0.55) || w1.clone();
      const seg01 = w0.distanceTo(w1), seg12 = w1.distanceTo(w2), seg20 = w2.distanceTo(w0);
      const totalLen = seg01 + seg12 + seg20;

      const root = new THREE.Group();
      const scale = R(0.68, 0.92);
      root.scale.setScalar(scale);
      const bodyGrp = new THREE.Object3D();
      root.add(bodyGrp);

      // 2 antennae
      const ants = [-1, 1].map(sgn => {
        const m = new THREE.Object3D();
        m.position.set(sgn * 0.022, 0.036, 0.17);
        m.rotation.set(0.15, sgn * 0.25, 0);
        bodyGrp.add(m);
        return m;
      });

      // 2 articulated 5-joint chelipeds + hinged pincer
      const claws = [-1, 1].map(sgn => {
        const shoulder = new THREE.Object3D();
        shoulder.position.set(sgn * 0.125, 0.01, 0.135);
        const wrist = new THREE.Object3D();
        wrist.position.set(0, 0, 0.17);
        const pincer = new THREE.Object3D();
        pincer.position.set(0, 0.012, 0.06);
        wrist.add(pincer);
        shoulder.add(wrist);
        bodyGrp.add(shoulder);
        return { sgn, shoulder, wrist, pincer };
      });

      // 6 articulated IK leg hierarchies
      const legs = legConfigs.map(cfg => {
        const hipPivot = new THREE.Object3D();
        hipPivot.position.set(cfg.hx, cfg.hy, cfg.hz);
        const kneePivot = new THREE.Object3D();
        kneePivot.position.set(0, 0, L1);
        hipPivot.add(kneePivot);
        root.add(hipPivot);
        const initFx = w0.x + cfg.restFootX * scale, initFz = w0.z + cfg.restFootZ * scale;
        const initFoot = new THREE.Vector3(initFx, rayHeight(initFx, initFz), initFz);
        return {
          ...cfg, hipPivot, kneePivot,
          plantedWorld: initFoot.clone(), stepStart: initFoot.clone(), stepTarget: initFoot.clone(),
          stepping: false, stepProg: 0,
        };
      });

      const initA = R(0, 6.283);
      crabs.push({
        root, bodyGrp, ants, claws, legs, scale,
        wps: [w0, w1, w2], segLens: [seg01, seg12, seg20], totalLen,
        pathS: R(0, Math.max(totalLen, 0.01)), walkSpeed: R(0.15, 0.22),
        walkDur: R(4.2, 6.6), pauseDur: R(4.0, 7.2), cycOff: rand(),
        diagBias: R(-0.20, 0.20), walkBlend: totalLen > 0.15 ? 1 : 0,
        clawPhase: R(0, 6.28), smoothNrm: rNrm.clone(),
        headDir: new THREE.Vector3(Math.sin(initA), 0, Math.cos(initA)),
        livePos: w0.clone(), activeTripod: 0,
      });
    }

    const up = new THREE.Vector3(0, 1, 0), iq = new THREE.Quaternion(), yawQ = new THREE.Quaternion(), worldUpQ = new THREE.Quaternion();
    const invMat = new THREE.Matrix4(), idealWorld = new THREE.Vector3(), localFoot = new THREE.Vector3();
    const zFwd = new THREE.Vector3(0, 0, 1), qHip = new THREE.Quaternion(), qKnee = new THREE.Quaternion(), mvDir = new THREE.Vector3();
    let prevT = -1;

    function update(t) {
      const dt = prevT < 0 ? 0.016 : Math.min(Math.max(t - prevT, 0), 0.1);
      prevT = t;
      crabs.forEach((cr, ci) => {
        const cycDur = cr.walkDur + cr.pauseDur;
        const uCyc = (t / cycDur + cr.cycOff) % 1.0;
        const isWalking = cr.totalLen > 0.15 && uCyc < (cr.walkDur / cycDur);
        const targetBlend = isWalking ? 1.0 : 0.0;
        cr.walkBlend += (targetBlend - cr.walkBlend) * (1 - Math.exp(-dt * 5.0));
        cr.clawPhase += dt * (isWalking ? 1.5 : 2.8);

        if (cr.totalLen > 0.15) {
          cr.pathS = (cr.pathS + dt * cr.walkSpeed * cr.walkBlend) % cr.totalLen;
          let s = cr.pathS, idxSeg = 0;
          if (s >= cr.segLens[0]) {
            s -= cr.segLens[0]; idxSeg = 1;
            if (s >= cr.segLens[1]) { s -= cr.segLens[1]; idxSeg = 2; }
          }
          const a = cr.wps[idxSeg], b = cr.wps[(idxSeg + 1) % 3];
          const lSeg = Math.max(cr.segLens[idxSeg], 0.001);
          const f = clamp(s / lSeg, 0, 1);
          const px = lerp(a.x, b.x, f), pz = lerp(a.z, b.z, f);
          surfaceAt(px, pz, rPos, rNrm);
          cr.smoothNrm.lerp(rNrm, 1 - Math.exp(-dt * 6.0)).normalize();
          cr.root.position.copy(rPos).addScaledVector(cr.smoothNrm, 0.165 * cr.scale);

          mvDir.set(b.x - a.x, 0, b.z - a.z);
          if (mvDir.lengthSq() > 1e-6) {
            mvDir.normalize();
            const diagAng = cr.diagBias + (isWalking ? 0 : Math.sin(cr.clawPhase * 0.45) * 0.16);
            const ca = Math.cos(diagAng), sa = Math.sin(diagAng);
            const tx = mvDir.x * ca - mvDir.z * sa, tz = mvDir.x * sa + mvDir.z * ca;
            cr.headDir.x += (tx - cr.headDir.x) * (1 - Math.exp(-dt * 3.0));
            cr.headDir.z += (tz - cr.headDir.z) * (1 - Math.exp(-dt * 3.0));
            cr.headDir.normalize();
          }
        } else {
          surfaceAt(cr.wps[0].x, cr.wps[0].z, rPos, rNrm);
          cr.smoothNrm.lerp(rNrm, 1 - Math.exp(-dt * 4.0)).normalize();
          cr.root.position.copy(rPos).addScaledVector(cr.smoothNrm, 0.165 * cr.scale);
        }

        iq.setFromUnitVectors(up, cr.smoothNrm).slerp(worldUpQ, 0.42);
        yawQ.setFromAxisAngle(up, Math.atan2(cr.headDir.x, cr.headDir.z));
        cr.root.quaternion.copy(iq).multiply(yawQ);
        cr.bodyGrp.position.y = Math.sin(cr.clawPhase * 1.4) * 0.006;
        cr.root.updateMatrix();
        cr.root.matrixWorld.copy(cr.root.matrix);
        invMat.copy(cr.root.matrixWorld).invert();
        cr.livePos.copy(cr.root.position);

        // Animate antennae & probing chelipeds + hinged pincer snap
        const probeAmt = 0.28 + 0.72 * (1.0 - cr.walkBlend);
        cr.ants.forEach((a, ai) => {
          const sgn = ai === 0 ? -1 : 1;
          a.rotation.x = 0.15 + Math.sin(cr.clawPhase * 2.4 + ai * 1.5) * 0.18;
          a.rotation.y = sgn * (0.28 + Math.cos(cr.clawPhase * 1.8 + ai) * 0.22);
        });
        cr.claws.forEach(cl => {
          const ph = cr.clawPhase + cl.sgn * 1.1;
          cl.shoulder.rotation.set(0.28 + Math.sin(ph) * 0.22 * probeAmt, -cl.sgn * (0.36 + Math.cos(ph * 0.7) * 0.16 * probeAmt), 0);
          cl.wrist.rotation.set(0.22 * probeAmt, -cl.sgn * 0.42, 0);
          cl.pincer.rotation.x = -0.05 - Math.max(0, Math.sin(ph * 1.6)) * 0.42 * probeAmt;
        });

        // Analytical 2-Bone IK + World-Locked Alternating Tripod Footholds
        const anyStepping = cr.legs.some(l => l.stepping);
        if (!anyStepping) {
          let maxStretch = 0, needTripod = -1;
          for (const l of cr.legs) {
            idealWorld.set(l.restFootX, -0.165, l.restFootZ).applyMatrix4(cr.root.matrixWorld);
            idealWorld.y = rayHeight(idealWorld.x, idealWorld.z);
            const dist = idealWorld.distanceTo(l.plantedWorld);
            if (dist > maxStretch) { maxStretch = dist; needTripod = l.tripod; }
          }
          if (maxStretch > 0.18 * cr.scale && needTripod >= 0) {
            for (const l of cr.legs) {
              if (l.tripod === needTripod) {
                l.stepping = true;
                l.stepProg = 0;
                l.stepStart.copy(l.plantedWorld);
                idealWorld.set(l.restFootX, -0.165, l.restFootZ).applyMatrix4(cr.root.matrixWorld);
                idealWorld.x += cr.headDir.x * cr.walkSpeed * cr.walkBlend * 0.35;
                idealWorld.z += cr.headDir.z * cr.walkSpeed * cr.walkBlend * 0.35;
                idealWorld.y = rayHeight(idealWorld.x, idealWorld.z);
                l.stepTarget.copy(idealWorld);
              }
            }
          }
        }

        for (const l of cr.legs) {
          if (l.stepping) {
            l.stepProg = Math.min(1, l.stepProg + dt * 3.8);
            const ease = s01(0, 1, l.stepProg);
            idealWorld.lerpVectors(l.stepStart, l.stepTarget, ease);
            idealWorld.y += Math.sin(ease * Math.PI) * 0.12 * cr.scale;
            if (l.stepProg >= 1) { l.stepping = false; l.plantedWorld.copy(l.stepTarget); }
          } else {
            idealWorld.copy(l.plantedWorld);
          }
          localFoot.copy(idealWorld).applyMatrix4(invMat);
          const { dir1, dir2 } = solveCrabLegIK(l.hx, l.hy, l.hz, localFoot.x, localFoot.y, localFoot.z, L1, L2);
          qHip.setFromUnitVectors(zFwd, dir1);
          l.hipPivot.quaternion.copy(qHip);
          qKnee.setFromUnitVectors(zFwd, dir2);
          l.kneePivot.quaternion.copy(qHip).invert().multiply(qKnee);
        }

        cr.root.updateMatrixWorld(true);
        caraIM.setMatrixAt(ci, cr.bodyGrp.matrixWorld);
        cr.ants.forEach((a, ai) => antIM.setMatrixAt(ci * 2 + ai, a.matrixWorld));
        cr.claws.forEach((cl, ki) => {
          clawArmIM.setMatrixAt(ci * 2 + ki, cl.shoulder.matrixWorld);
          palmIM.setMatrixAt(ci * 2 + ki, cl.wrist.matrixWorld);
          dactylIM.setMatrixAt(ci * 2 + ki, cl.pincer.matrixWorld);
        });
        cr.legs.forEach((l, li) => {
          merusIM.setMatrixAt(ci * 6 + li, l.hipPivot.matrixWorld);
          lowerLegIM.setMatrixAt(ci * 6 + li, l.kneePivot.matrixWorld);
        });
      });
      allCrabIM.forEach(im => { im.instanceMatrix.needsUpdate = true; });
    }
    update(0);
    return {
      update,
      getAnchorPos(out) { return out.copy(crabs[0].livePos); }
    };
  }

  // ================================================================ RIG 3: 61-BONE SKINNED GIANT PACIFIC OCTOPUS
  function createRiggedGiantOctopuses(octoTex, profile, rayHeight, surfaceAt, deepRocks) {
    // Skeleton: B0 Head(0), B1..B3 Mantle(1..3), B4 Siphon(4), Arms 0..7 x 7 bones = 56 (5..60) => 61 bones!
    const parts = [];
    // 1. Head / Eyebrows / Eye Bulges (B0)
    const headRaw = new THREE.SphereGeometry(0.115, 18, 12);
    headRaw.scale(1.05, 0.92, 1.15);
    headRaw.translate(0, 0.01, 0.04);
    parts.push(prepSkinnedGeo(headRaw, () => [0, 1.0], null, (_x, y, z) => [
      clamp(0.70 + z * 0.35, 0.62, 0.85), clamp(0.68 + y * 0.95, 0.45, 0.92),
    ]));
    for (const sgn of [-1, 1]) {
      const eye = new THREE.SphereGeometry(0.028, 10, 8);
      eye.translate(sgn * 0.095, 0.078, 0.06);
      parts.push(prepSkinnedGeo(eye, () => [0, 1.0], (_x, y, _z, _u, _v, c) => c.setHex(Math.abs(y - 0.078) < 0.008 ? 0x0b0809 : 0x5c3424), () => [0.73, 0.86]));
    }
    // 2. Bulbous Pear Mantle Dome (B1..B3 along +Z/+Y)
    const mRings = [];
    const nMR = 20;
    for (let i = 0; i < nMR; i++) {
      const f = i / (nMR - 1);
      const rEnv = Math.sin(Math.pow(f, 0.65) * Math.PI) * 0.145 + (1 - f) * 0.04;
      mRings.push({
        cx: 0, cy: 0.045 + Math.sin(f * Math.PI * 0.75) * 0.065, cz: 0.07 + f * 0.40,
        rx: Math.max(0.012, rEnv * 0.95), ry: Math.max(0.012, rEnv * 1.08),
      });
    }
    const mantleRaw = buildLoftedTube(mRings, 18, false, true);
    parts.push(prepSkinnedGeo(mantleRaw, (_x, _y, z) => {
      const f = clamp((z - 0.07) / 0.40, 0, 1);
      if (f < 0.34) { const w = s01(0, 0.34, f); return [0, 1 - w, 1, w]; }
      if (f < 0.68) { const w = s01(0.34, 0.68, f); return [1, 1 - w, 2, w]; }
      const w = s01(0.68, 1.0, f); return [2, 1 - w, 3, w];
    }, null, (_x, y, z) => [
      clamp(0.68 + (z - 0.07) * 0.74, 0.66, 0.97), clamp(0.64 + (y - 0.05) * 1.6, 0.44, 0.95),
    ]));
    // 3. Muscular Siphon Tube (B4)
    const siphRaw = new THREE.CylinderGeometry(0.022, 0.032, 0.12, 10);
    siphRaw.rotateX(Math.PI * 0.62);
    siphRaw.translate(0, -0.055, 0.02);
    parts.push(prepSkinnedGeo(siphRaw, () => [4, 1.0], null, () => [0.76, 0.62]));

    // 4. Interbrachial Webbing Skirt + 8 Independent 7-Bone Sucker-Lined 3D Arms
    const webRaw = new THREE.ConeGeometry(0.155, 0.16, 16, 2, true);
    webRaw.rotateX(-Math.PI / 2);
    webRaw.translate(0, -0.02, -0.08);
    parts.push(prepSkinnedGeo(webRaw, () => [0, 1.0], null, (x, _y, z) => [
      clamp(0.58 + z, 0.45, 0.66), clamp(0.45 + x, 0.30, 0.62),
    ]));

    const suckerCream = new THREE.Color(0xf4dcd0);
    const armAngles = Array.from({ length: 8 }, (_, a) => (a / 8) * Math.PI * 2 + 0.39);
    const armLen = 0.72;
    for (let a = 0; a < 8; a++) {
      const ang = armAngles[a];
      const baseBone = 5 + a * 7;
      const sx = Math.cos(ang) * 0.085, sy = -0.025 + Math.sin(ang) * 0.068;
      const aRings = [];
      const nAR = 22;
      for (let k = 0; k < nAR; k++) {
        const f = k / (nAR - 1);
        const rad = 0.036 * Math.pow(1.0 - f * 0.88, 1.15);
        aRings.push({
          cx: sx * (1 - f * 0.35), cy: sy * (1 - f * 0.35), cz: -0.04 - f * armLen,
          rx: Math.max(0.003, rad), ry: Math.max(0.003, rad),
        });
      }
      const skinArm = (_x, _y, z) => {
        const f = clamp((-0.04 - z) / armLen, 0, 1);
        const seg = f * 6.0;
        const k0 = Math.min(5, Math.floor(seg));
        const w1 = s01(0, 1, seg - k0);
        if (f < 0.08) {
          const blend = s01(0, 0.08, f);
          return [0, 1 - blend, baseBone, blend];
        }
        return [baseBone + k0, 1 - w1, baseBone + k0 + 1, w1];
      };
      const armRaw = buildLoftedTube(aRings, 10, false, true);
      parts.push(prepSkinnedGeo(armRaw, skinArm, null, (_x, _y, z) => [
        clamp(0.55 - ((-0.04 - z) / armLen) * 0.50, 0.04, 0.62), 0.35,
      ]));

      // Double row of sculpted pale cream suckers along ventral inside face (-inward toward mouth)
      const inX = -Math.cos(ang), inY = -Math.sin(ang);
      for (let sk = 1; sk < 11; sk++) {
        const f = sk / 12.5;
        const cz = -0.05 - f * (armLen * 0.88);
        const rad = 0.036 * Math.pow(1.0 - f * 0.88, 1.15);
        const sideS = sk % 2 === 0 ? 1 : -1;
        const ox = -Math.sin(ang) * sideS * rad * 0.35, oy = Math.cos(ang) * sideS * rad * 0.35;
        const sGeo = new THREE.CylinderGeometry(rad * 0.38, rad * 0.44, rad * 0.38, 7);
        sGeo.translate(sx * (1 - f * 0.35) + inX * rad * 0.88 + ox, sy * (1 - f * 0.35) + inY * rad * 0.88 + oy, cz);
        parts.push(prepSkinnedGeo(sGeo, skinArm, (_x, _y, _z, _u, _v, c) => c.copy(suckerCream), () => [0.46, 0.36]));
      }
    }

    const octoGeo = mergeGeometries(parts);
    const octoMat = makeSkinnedUnderwaterMat({
      key: 'okh_octo_skinned', map: octoTex, roughness: 0.38, metalness: 0.02, envMapIntensity: 0.48,
      rimCol: [0.85, 0.36, 0.24], rimStrength: 0.24, hasChroma: true,
    });
    const chromaU = octoMat.userData.chromaUniform;

    function buildOctoRig() {
      const bones = [];
      const b0 = new THREE.Bone(); b0.position.set(0, 0, 0); bones.push(b0); // 0
      const b1 = new THREE.Bone(); b1.position.set(0, 0.02, 0.09); b0.add(b1); bones.push(b1); // 1
      const b2 = new THREE.Bone(); b2.position.set(0, 0.03, 0.14); b1.add(b2); bones.push(b2); // 2
      const b3 = new THREE.Bone(); b3.position.set(0, 0.01, 0.14); b2.add(b3); bones.push(b3); // 3
      const b4 = new THREE.Bone(); b4.position.set(0, -0.055, 0.02); b0.add(b4); bones.push(b4); // 4
      const segLen = armLen / 6.0;
      const armChains = [];
      for (let a = 0; a < 8; a++) {
        const ang = armAngles[a];
        const chain = [];
        const base = new THREE.Bone();
        base.position.set(Math.cos(ang) * 0.085, -0.025 + Math.sin(ang) * 0.068, -0.04);
        b0.add(base);
        bones.push(base); chain.push(base);
        let parent = base;
        for (let j = 1; j < 7; j++) {
          const jb = new THREE.Bone();
          jb.position.set(0, 0, -segLen);
          parent.add(jb);
          bones.push(jb); chain.push(jb);
          parent = jb;
        }
        armChains.push({ ang, chain });
      }
      const mesh = new THREE.SkinnedMesh(octoGeo, octoMat);
      mesh.frustumCulled = false;
      mesh.add(b0);
      mesh.updateMatrixWorld(true);
      mesh.bind(new THREE.Skeleton(bones));
      scene.add(mesh);
      return { mesh, b0, mBones: [b1, b2, b3], siphon: b4, armChains };
    }

    const rPos = new THREE.Vector3(), rNrm = new THREE.Vector3();
    const sampleLedge = (cx, cz, rad) => {
      sampleRockSurface(cx, cz, rad, 0.18, 0.48, rayHeight, surfaceAt, deepRocks, rPos, rNrm);
      return rPos.clone();
    };

    const octopuses = [
      {
        kind: 'cruiser', scale: 1.38, period: 3.1, cycOff: 0.12, tau: 2.0, phase: 0.15,
        dir: new THREE.Vector3(0, 0, -1), livePos: new THREE.Vector3(17.5, 5.4, -3.5), rig: buildOctoRig(),
        path: (tau, o) => o.set(17.4 + Math.cos(tau * 0.28) * 2.1, 5.3 + Math.sin(tau * 0.52) * 0.85, -3.4 + Math.sin(tau * 0.24) * 5.4),
      },
      {
        kind: 'cruiser', scale: 1.28, period: 3.4, cycOff: 0.58, tau: 9.5, phase: 0.62,
        dir: new THREE.Vector3(0, 0, 1), livePos: new THREE.Vector3(19.2, 4.8, -5.2), rig: buildOctoRig(),
        path: (tau, o) => o.set(19.2 + Math.sin(tau * 0.24) * 2.0, 4.8 + Math.cos(tau * 0.48) * 0.80, -5.2 + Math.cos(tau * 0.22) * 5.6),
      },
      {
        kind: 'crawler', scale: 1.24, legDur: 22.0, off: 0.08, phase: 0.33, rig: buildOctoRig(),
        ledgeA: sampleLedge(13.8, -2.5, 1.8), ledgeB: sampleLedge(14.7, -4.8, 1.8),
        dir: new THREE.Vector3(-0.4, 0.2, -0.9), livePos: new THREE.Vector3(13.8, 5.0, -2.5),
      },
      {
        kind: 'crawler', scale: 1.15, legDur: 24.0, off: 0.85, phase: 0.81, rig: buildOctoRig(),
        ledgeA: sampleLedge(12.2, -4.2, 2.2), ledgeB: sampleLedge(14.2, -0.8, 2.0),
        dir: new THREE.Vector3(-0.3, 0.2, -0.9), livePos: new THREE.Vector3(12.2, 4.8, -4.2),
      },
    ];

    const p0 = new THREE.Vector3(), p1 = new THREE.Vector3(), dVec = new THREE.Vector3(), lookT = new THREE.Vector3();
    let prevT = -1;

    function update(t) {
      const dt = prevT < 0 ? 0.016 : Math.min(Math.max(t - prevT, 0), 0.1);
      prevT = t;
      let maxChroma = 0.4;

      octopuses.forEach(oct => {
        let pulse = 0, crawl = 0, chroma = 0.5;
        if (oct.kind === 'cruiser') {
          const uCyc = (t / oct.period + oct.cycOff) % 1.0;
          let speedMult, pitchBoost = 0;
          if (uCyc < 0.34) {
            const s = uCyc / 0.34;
            pulse = -0.85 * Math.sin(s * Math.PI * 0.5); speedMult = 0.28; pitchBoost = -0.05 * s;
          } else if (uCyc < 0.54) {
            const s = s01(0.34, 0.54, uCyc);
            pulse = lerp(-0.85, 1.0, s); speedMult = lerp(0.28, 2.65, s); pitchBoost = 0.12 * s;
          } else {
            const s = (uCyc - 0.54) / 0.46;
            pulse = Math.exp(-s * 3.8); speedMult = 0.30 + 2.35 * Math.exp(-s * 3.4); pitchBoost = 0.10 * Math.exp(-s * 3.0);
          }
          oct.tau += dt * speedMult * 0.34;
          oct.path(oct.tau, p0);
          oct.path(oct.tau + 0.14, p1);
          p0.y = Math.max(p0.y, rayHeight(p0.x, p0.z) + 1.32) + (pulse > 0 ? pulse * 0.08 : pulse * 0.05);
          p1.y = Math.max(p1.y, rayHeight(p1.x, p1.z) + 1.32);
          dVec.subVectors(p1, p0); dVec.y += pitchBoost * 0.35;
          chroma = clamp(0.35 + Math.max(0, pulse) * 0.65, 0, 1);
        } else {
          const legU = (t / oct.legDur + oct.off) % 2.0;
          const fromPos = legU < 1.0 ? oct.ledgeA : oct.ledgeB;
          const toPos = legU < 1.0 ? oct.ledgeB : oct.ledgeA;
          const u = legU % 1.0;
          if (u < 0.46) {
            const creep = t * 0.22 + oct.phase * 6.28;
            p0.set(fromPos.x + Math.sin(creep) * 0.28, 0, fromPos.z + Math.cos(creep * 0.85) * 0.28);
            p0.y = rayHeight(p0.x, p0.z) + 0.24 * oct.scale;
            dVec.set(toPos.x - fromPos.x, 0, toPos.z - fromPos.z);
            if (dVec.lengthSq() > 1e-6) dVec.normalize(); else dVec.set(-0.5, 0, -0.8);
            dVec.y = 0.22; dVec.normalize();
            crawl = 1.0; pulse = 0.30 * Math.sin(t * 1.45 + oct.phase * 6.28); chroma = 0.78;
          } else if (u < 0.80) {
            const h = (u - 0.46) / 0.34;
            crawl = 1.0 - s01(0.0, 0.16, h);
            const j1 = Math.exp(-Math.pow((h - 0.14) / 0.09, 2)) * 0.95;
            const j2 = Math.exp(-Math.pow((h - 0.50) / 0.09, 2)) * 0.88;
            pulse = clamp(j1 + j2 - 0.25 * (1 - j1 - j2), -0.6, 1.0);
            chroma = 0.48 + Math.max(0, pulse) * 0.52;
            const prog = clamp(h + (s01(0.08, 0.32, h) * 0.08 - s01(0.32, 0.44, h) * 0.04), 0, 1);
            p0.lerpVectors(fromPos, toPos, prog); p1.lerpVectors(fromPos, toPos, Math.min(1, h + 0.04));
            p0.y = Math.max(p0.y + Math.sin(prog * Math.PI) * 1.55 + 0.26 * oct.scale, rayHeight(p0.x, p0.z) + 0.24 * oct.scale);
            p1.y += Math.sin(Math.min(1, h + 0.04) * Math.PI) * 1.55 + 0.26 * oct.scale;
            dVec.subVectors(p1, p0);
          } else {
            const h = (u - 0.80) / 0.20;
            crawl = s01(0.0, 0.65, h); pulse = 0.25 * Math.sin(t * 1.6); chroma = 0.92;
            p0.set(toPos.x, lerp(toPos.y + 0.32, rayHeight(toPos.x, toPos.z) + 0.24 * oct.scale, s01(0.0, 0.8, h)), toPos.z);
            dVec.set(toPos.x - fromPos.x, 0, toPos.z - fromPos.z);
            if (dVec.lengthSq() > 1e-6) dVec.normalize(); else dVec.set(-0.5, 0, -0.8);
            dVec.y = lerp(-0.18, 0.22, s01(0.1, 0.9, h)); dVec.normalize();
          }
        }
        maxChroma = Math.max(maxChroma, chroma);
        if (dVec.lengthSq() > 1e-8) oct.dir.lerp(dVec.normalize(), 1 - Math.exp(-dt * 4.5)).normalize();
        const { mesh, mBones, siphon, armChains } = oct.rig;
        mesh.position.copy(p0);
        mesh.lookAt(lookT.copy(p0).add(oct.dir));
        mesh.scale.setScalar(oct.scale);
        oct.livePos.copy(p0);

        // Pose Mantle (inhale expand vs jet squeeze), Siphon, and all 8 x 7 Arm Bones!
        const radScale = 1.0 - pulse * 0.16;
        const lenScale = 1.0 + pulse * 0.08;
        mBones.forEach((mb, mi) => {
          mb.scale.set(radScale, radScale, lenScale);
          mb.rotation.x = crawl * (0.12 - mi * 0.04) + Math.sin(t * 1.3 + oct.phase * 6.28) * 0.05;
        });
        siphon.rotation.set(-0.2 + Math.max(0, pulse) * 0.25, Math.sin(t * 1.2 + oct.phase) * 0.2, 0);

        const squeeze = clamp(pulse, 0, 1) * (1 - crawl);
        armChains.forEach((ac, ai) => {
          const flare = lerp(lerp(0.28, 0.06, squeeze), 0.72, crawl);
          const ca = Math.cos(ac.ang), sa = Math.sin(ac.ang);
          const armPh = t * (crawl > 0.5 ? 2.2 : 1.9) + ai * 0.95 + oct.phase * 6.28;
          ac.chain.forEach((bn, j) => {
            if (j === 0) {
              // Radial outward flare at base (rotate into arm azimuth)
              bn.rotation.set(
                -sa * flare + Math.sin(armPh) * 0.12,
                ca * flare + Math.cos(armPh * 0.8) * 0.12,
                0
              );
            } else {
              const bend = Math.sin(armPh - j * 0.72) * lerp(0.18, 0.06, squeeze) - crawl * 0.08;
              const curl = Math.cos(armPh * 0.75 - j * 0.85) * lerp(0.14, 0.05, squeeze);
              bn.rotation.set(bend * Math.abs(sa) + curl * 0.3, bend * Math.abs(ca) - curl * 0.3, 0);
            }
          });
        });
      });
      if (chromaU) chromaU.value = maxChroma;
    }
    update(0);
    return { update, getAnchorPos(out) { return out.copy(octopuses[0].livePos); } };
  }

  // ================================================================ RIG 4: 13-BONE SKINNED SPOTTED SEAL
  function createRiggedSpottedSeals(sealTex, profile) {
    // 13 Bones: B0 Pelvis(-0.24), B1 Lumbar(-0.12), B2 MidTorso(0.02), B3 Chest(0.18), B4 Neck(0.32), B5 Head(0.41),
    // B6/7 L-ForeFlipper, B8/9 R-ForeFlipper, B10 L-HindFlipper, B11 R-HindFlipper, B12 Tail
    const parts = [];
    const bz = [-0.24, -0.12, 0.02, 0.18, 0.32, 0.41];
    const rTable = [
      { z: -0.26, rx: 0.048, ry: 0.044, y: -0.01 },
      { z: -0.14, rx: 0.082, ry: 0.075, y: 0.00 },
      { z: 0.02,  rx: 0.118, ry: 0.106, y: 0.005 },
      { z: 0.18,  rx: 0.120, ry: 0.108, y: 0.004 },
      { z: 0.30,  rx: 0.088, ry: 0.084, y: 0.014 },
      { z: 0.38,  rx: 0.074, ry: 0.072, y: 0.024 },
      { z: 0.46,  rx: 0.044, ry: 0.040, y: 0.012 },
      { z: 0.50,  rx: 0.016, ry: 0.014, y: 0.005 },
    ];
    const sampleProf = z => {
      const iMax = rTable.length - 1;
      if (z <= rTable[0].z) return rTable[0];
      if (z >= rTable[iMax].z) return rTable[iMax];
      for (let i = 0; i < iMax; i++) {
        if (z <= rTable[i + 1].z) {
          const f = (z - rTable[i].z) / (rTable[i + 1].z - rTable[i].z);
          return {
            rx: lerp(rTable[i].rx, rTable[i + 1].rx, f),
            ry: lerp(rTable[i].ry, rTable[i + 1].ry, f),
            y: lerp(rTable[i].y, rTable[i + 1].y, f),
          };
        }
      }
      return rTable[0];
    };
    const bRings = [];
    for (let ir = 0; ir <= 26; ir++) {
      const z = lerp(-0.26, 0.50, ir / 26);
      const { rx, ry, y } = sampleProf(z);
      bRings.push({ cx: 0, cy: y, cz: z, rx, ry });
    }
    const bodyTube = buildLoftedTube(bRings, 18, true, true);
    const skinSpine = (_x, _y, z) => {
      for (let k = 0; k < 5; k++) {
        if (z <= bz[k + 1]) {
          const w = s01(bz[k], bz[k + 1], z);
          return [k, 1 - w, k + 1, w];
        }
      }
      return [5, 1.0];
    };
    parts.push(prepSkinnedGeo(bodyTube, skinSpine, null, (_x, y, z, _u, uvA) => {
      const uTex = clamp((z + 0.48) / 0.98, 0.24, 0.97);
      const th = uvA * Math.PI * 2;
      return [uTex, clamp(0.50 + 0.36 * Math.sin(th), 0.14, 0.88)];
    }));

    // 2 Shiny Dark Eyes & Curved Whiskers attached to B5 Head
    for (const sgn of [-1, 1]) {
      const eye = new THREE.SphereGeometry(0.015, 8, 6);
      eye.translate(sgn * 0.044, 0.036, 0.425);
      parts.push(prepSkinnedGeo(eye, () => [5, 1.0], (_x, _y, _z, _u, _v, c) => c.setHex(0x0b0e12), () => [0.91, 0.62]));
      for (let w = 0; w < 3; w++) {
        const wh = new THREE.CylinderGeometry(0.001, 0.0016, 0.055, 4);
        wh.rotateZ(sgn * (1.2 + w * 0.12));
        wh.rotateY(-sgn * 0.4);
        wh.translate(sgn * 0.036, -0.002 + w * 0.005, 0.478 - w * 0.004);
        parts.push(prepSkinnedGeo(wh, () => [5, 1.0], (_x, _y, _z, _u, _v, c) => c.setHex(0xd6dad4), () => [0.95, 0.42]));
      }
    }

    // Separate 2-Bone Fore-Flippers (B6/B7 Left +X, B8/B9 Right -X)
    for (let s = 0; s < 2; s++) {
      const sgn = s === 0 ? 1 : -1;
      const bA = s === 0 ? 6 : 8, bB = bA + 1;
      const fg = new THREE.BoxGeometry(0.022, 0.058, 0.15);
      fg.scale(1, 0.85, 1);
      // Pivot at (sgn*0.105, -0.042, 0.18), blade trails outboard-aft (-Z, outward +/-X)
      const fp = fg.attributes.position;
      for (let i = 0; i < fp.count; i++) {
        const x0 = fp.getX(i), y0 = fp.getY(i), z0 = fp.getZ(i);
        const f = clamp((0.075 - z0) / 0.15, 0, 1);
        const taper = 1.0 - f * 0.35;
        fp.setXYZ(i, sgn * (0.105 + f * 0.045) + x0, -0.042 + y0 * taper, 0.18 - f * 0.15);
      }
      fg.computeVertexNormals();
      parts.push(prepSkinnedGeo(fg, (_x, _y, z) => {
        const f = clamp((0.18 - z) / 0.15, 0, 1);
        return [bA, 1 - f, bB, f];
      }, null, (_x, _y, z) => [clamp(0.68 - (0.18 - z) * 0.9, 0.56, 0.72), 0.25]));
    }

    // Separate Left & Right Hind Flippers (B10 Left +X, B11 Right -X) + Tail (B12)
    for (let s = 0; s < 2; s++) {
      const sgn = s === 0 ? 1 : -1;
      const hb = s === 0 ? 10 : 11;
      const hg = new THREE.BoxGeometry(0.016, 0.088, 0.22);
      const hp = hg.attributes.position;
      for (let i = 0; i < hp.count; i++) {
        const x0 = hp.getX(i), y0 = hp.getY(i), z0 = hp.getZ(i);
        const f = clamp((0.11 - z0) / 0.22, 0, 1);
        const flare = 0.45 + 0.65 * Math.pow(f, 0.7);
        hp.setXYZ(i, sgn * (0.022 + f * 0.032) + x0 * (1 - f * 0.3), -0.008 + y0 * flare, -0.26 - f * 0.22);
      }
      hg.computeVertexNormals();
      parts.push(prepSkinnedGeo(hg, () => [hb, 1.0], null, (_x, y, z) => [clamp(0.22 - (-0.26 - z) * 0.85, 0.03, 0.24), clamp(0.48 + y * 2.5, 0.30, 0.68)]));
    }
    const tailG = new THREE.ConeGeometry(0.024, 0.08, 6);
    tailG.rotateX(-Math.PI / 2);
    tailG.translate(0, -0.005, -0.29);
    parts.push(prepSkinnedGeo(tailG, () => [12, 1.0], null, () => [0.16, 0.48]));

    const sealGeo = mergeGeometries(parts);
    const sealMat = makeSkinnedUnderwaterMat({
      key: 'okh_seal_skinned', map: sealTex, roughness: 0.34, metalness: 0.04, envMapIntensity: 0.58,
      rimCol: [0.76, 0.96, 1.0], rimStrength: 0.26,
    });

    function buildSealRig() {
      const bones = [];
      const b0 = new THREE.Bone(); b0.position.set(0, -0.008, -0.24); bones.push(b0); // 0 Pelvis
      const b1 = new THREE.Bone(); b1.position.set(0, 0.008, 0.12); b0.add(b1); bones.push(b1); // 1 Lumbar
      const b2 = new THREE.Bone(); b2.position.set(0, 0.004, 0.14); b1.add(b2); bones.push(b2); // 2 MidTorso
      const b3 = new THREE.Bone(); b3.position.set(0, 0, 0.16); b2.add(b3); bones.push(b3); // 3 Chest
      const b4 = new THREE.Bone(); b4.position.set(0, 0.012, 0.14); b3.add(b4); bones.push(b4); // 4 Neck
      const b5 = new THREE.Bone(); b5.position.set(0, 0.008, 0.09); b4.add(b5); bones.push(b5); // 5 Head
      // Fore-flippers from Chest B3
      const b6 = new THREE.Bone(); b6.position.set(0.105, -0.046, 0.0); b3.add(b6); bones.push(b6); // 6 L-Fore0
      const b7 = new THREE.Bone(); b7.position.set(0.024, 0, -0.075); b6.add(b7); bones.push(b7); // 7 L-Fore1
      const b8 = new THREE.Bone(); b8.position.set(-0.105, -0.046, 0.0); b3.add(b8); bones.push(b8); // 8 R-Fore0
      const b9 = new THREE.Bone(); b9.position.set(-0.024, 0, -0.075); b8.add(b9); bones.push(b9); // 9 R-Fore1
      // Hind flippers & tail from Pelvis B0
      const b10 = new THREE.Bone(); b10.position.set(0.022, 0, -0.02); b0.add(b10); bones.push(b10); // 10 L-Hind
      const b11 = new THREE.Bone(); b11.position.set(-0.022, 0, -0.02); b0.add(b11); bones.push(b11); // 11 R-Hind
      const b12 = new THREE.Bone(); b12.position.set(0, 0.003, -0.02); b0.add(b12); bones.push(b12); // 12 Tail

      const mesh = new THREE.SkinnedMesh(sealGeo, sealMat);
      mesh.frustumCulled = false;
      mesh.add(b0);
      mesh.updateMatrixWorld(true);
      mesh.bind(new THREE.Skeleton(bones));
      scene.add(mesh);
      return { mesh, bones };
    }

    const makeLoop = pts => new THREE.CatmullRomCurve3(pts.map(([x, y, z]) => new THREE.Vector3(x, y, z)), true, 'centripetal');
    const seals = [
      {
        curve: makeLoop([
          [-0.8, 23.25, -1.8], [2.4, 20.6, -1.2], [5.4, 17.6, -3.2], [2.8, 15.6, -6.2],
          [-2.6, 15.8, -5.8], [-5.4, 18.2, -3.0], [-3.4, 21.0, -1.8],
        ]),
        u: 0.24, cycleDur: 26.0, glideOff: 0.05, scale: 1.72, strokePhase: 0.2, amp: 0.9, turnBias: 0,
        livePos: new THREE.Vector3(3.0, 17.0, -4.5), dir: new THREE.Vector3(0, 0, -1), rig: buildSealRig(),
      },
      {
        curve: makeLoop([
          [2.2, 23.25, -3.5], [0.2, 20.4, -6.4], [-4.2, 18.0, -5.4], [-3.8, 16.2, -1.2],
          [1.2, 16.6, -0.2], [4.4, 19.6, -1.6],
        ]),
        u: 0.68, cycleDur: 29.0, glideOff: 0.48, scale: 1.56, strokePhase: 2.1, amp: 0.2, turnBias: 0,
        livePos: new THREE.Vector3(-2.5, 16.4, -1.2), dir: new THREE.Vector3(1, 0, 0), rig: buildSealRig(),
      },
      {
        curve: makeLoop([
          [-3.2, 23.25, -0.5], [-6.8, 18.2, 1.8], [-8.4, 12.4, 5.2], [-3.6, 11.4, 3.0],
          [0.8, 15.2, -0.4], [-1.2, 20.2, -0.8],
        ]),
        u: 0.38, cycleDur: 34.0, glideOff: 0.77, scale: 1.64, strokePhase: 4.0, amp: 0.8, turnBias: 0,
        livePos: new THREE.Vector3(-6.0, 13.0, 3.0), dir: new THREE.Vector3(0, 0, 1), rig: buildSealRig(),
      },
    ];

    // Exhale bubble stream
    const BUB_N = 36;
    const exGeo = new THREE.IcosahedronGeometry(1, 1);
    const exMat = new THREE.MeshBasicMaterial({ color: 0xb8eef6, transparent: true, opacity: 0.52, depthWrite: false });
    const exMesh = new THREE.InstancedMesh(exGeo, exMat, BUB_N);
    exMesh.frustumCulled = false;
    const exhales = Array.from({ length: BUB_N }, () => ({ active: false, x: 0, y: 0, z: 0, rad: 0.03, vy: 0.4, ph: rand() * 6.28 }));
    let exCursor = 0, exCooldown = 0;
    scene.add(exMesh);

    const dm = new THREE.Object3D(), p0 = new THREE.Vector3(), p1 = new THREE.Vector3(), p2 = new THREE.Vector3();
    const curDir = new THREE.Vector3(), nextDir = new THREE.Vector3(), leftVec = new THREE.Vector3(), dDir = new THREE.Vector3();
    const upVec = new THREE.Vector3(0, 1, 0), lookT = new THREE.Vector3();
    let prevT = -1;

    function update(t) {
      const dt = prevT < 0 ? 0.016 : Math.min(Math.max(t - prevT, 0), 0.1);
      prevT = t;
      exCooldown -= dt;

      seals.forEach((sl, i) => {
        const distApex = Math.min(sl.u, 1.0 - sl.u);
        const surfSlow = 0.35 + 0.65 * s01(0.0, 0.06, distApex);
        const gCyc = (t / 7.5 + sl.glideOff) % 1.0;
        const inStroke = gCyc < 0.46 && distApex > 0.025;
        sl.amp += ((inStroke ? 1.0 : 0.04) - sl.amp) * (1 - Math.exp(-dt * 4.5));
        sl.strokePhase += dt * (inStroke ? 9.6 : 0.45);
        sl.u = (sl.u + (dt / sl.cycleDur) * surfSlow * (inStroke ? 1.26 : 0.78)) % 1.0;

        sl.curve.getPointAt(sl.u, p0);
        sl.curve.getPointAt((sl.u + 0.015) % 1.0, p1);
        sl.curve.getPointAt((sl.u + 0.030) % 1.0, p2);
        curDir.subVectors(p1, p0).normalize();
        nextDir.subVectors(p2, p1).normalize();
        curDir.y = clamp(curDir.y, -0.82, 0.82); curDir.normalize();
        leftVec.crossVectors(upVec, curDir).normalize();
        dDir.subVectors(nextDir, curDir);
        const rawTurn = clamp(leftVec.dot(dDir) * 6.5, -1.0, 1.0);
        sl.turnBias += (rawTurn - sl.turnBias) * (1 - Math.exp(-dt * 4.5));
        sl.dir.lerp(curDir, 1 - Math.exp(-dt * 6.0)).normalize();

        const bankRoll = -sl.turnBias * 0.26;
        let playRoll = 0.0;
        if (sl.u >= 0.43 && sl.u <= 0.67) {
          if (sl.u < 0.47) playRoll = Math.PI * s01(0.43, 0.47, sl.u);
          else if (sl.u <= 0.63) playRoll = Math.PI;
          else playRoll = Math.PI * (1.0 - s01(0.63, 0.67, sl.u));
        }

        const { mesh, bones } = sl.rig;
        mesh.position.copy(p0);
        mesh.lookAt(lookT.copy(p0).add(sl.dir));
        mesh.rotateZ(bankRoll + playRoll);
        mesh.scale.setScalar(sl.scale);
        sl.livePos.copy(p0);

        // Pose 13 Bones: spine, curious head turning, fore-flipper trim, alternating hind-flippers
        const ph = sl.strokePhase;
        const a = sl.amp;
        bones[0].rotation.y = Math.sin(ph) * 0.22 * a + sl.turnBias * 0.14;
        bones[1].rotation.y = Math.sin(ph + 0.5) * 0.16 * a + sl.turnBias * 0.12;
        bones[2].rotation.y = sl.turnBias * 0.08;
        bones[3].rotation.y = sl.turnBias * 0.10;
        const glance = Math.sin(t * 0.85 + i * 2.1) * 0.18;
        bones[4].rotation.set(distApex < 0.14 ? 0.16 : 0.0, sl.turnBias * 0.22 + glance * 0.5, 0);
        bones[5].rotation.set(distApex < 0.14 ? 0.14 : Math.sin(t * 0.65 + i) * 0.06, sl.turnBias * 0.20 + glance * 0.5, 0);

        // Fore-flippers flare asymmetrically on turns & surface pause, tuck sleekly on glide
        const trimL = Math.max(0, -sl.turnBias) * 0.45 + (distApex < 0.06 ? 0.35 : 0.06);
        const trimR = Math.max(0, sl.turnBias) * 0.45 + (distApex < 0.06 ? 0.35 : 0.06);
        bones[6].rotation.set(-0.08, trimL, -trimL * 0.4);
        bones[7].rotation.y = trimL * 0.35;
        bones[8].rotation.set(-0.08, -trimR, trimR * 0.4);
        bones[9].rotation.y = -trimR * 0.35;

        // Paired Hind Flippers: alternating sculling strokes + hydrofoil twist, streamlined during glide
        const strokeYaw = Math.sin(ph - 0.6) * 0.38 * a;
        const feather = Math.cos(ph - 0.6) * 0.24 * a;
        bones[10].rotation.set(0, -0.06 + strokeYaw, feather);
        bones[11].rotation.set(0, 0.06 - strokeYaw, -feather);
        bones[12].rotation.y = Math.sin(ph - 0.4) * 0.12 * a;

        if (sl.u > 0.03 && sl.u < 0.16 && exCooldown <= 0) {
          const eb = exhales[exCursor];
          eb.active = true;
          eb.x = p0.x + sl.dir.x * 0.65 * sl.scale + R(-0.08, 0.08);
          eb.y = p0.y + sl.dir.y * 0.65 * sl.scale;
          eb.z = p0.z + sl.dir.z * 0.65 * sl.scale + R(-0.08, 0.08);
          eb.rad = R(0.018, 0.042); eb.vy = R(0.42, 0.72);
          exCursor = (exCursor + 1) % BUB_N; exCooldown = 0.11;
        }
      });

      for (let j = 0; j < BUB_N; j++) {
        const eb = exhales[j];
        if (!eb.active) { dm.position.set(0, -50, 0); dm.scale.setScalar(0.001); }
        else {
          eb.y += eb.vy * dt; if (eb.y >= SURF - 0.14) eb.active = false;
          dm.position.set(eb.x + Math.sin(t * 5.0 + eb.ph) * 0.04, eb.y, eb.z + Math.cos(t * 4.5 + eb.ph) * 0.04);
          dm.rotation.set(0, 0, 0); dm.scale.set(eb.rad, eb.rad * 0.8, eb.rad);
        }
        dm.updateMatrix(); exMesh.setMatrixAt(j, dm.matrix);
      }
      exMesh.instanceMatrix.needsUpdate = true;
    }
    update(0);
    return { update, getAnchorPos(out) { return out.copy(seals[0].livePos); } };
  }

  // ================================================================ RIG 5: 3D VOLUMETRIC ARTICULATED CLIONE
  function createRiggedCliones(clioneTex, profile) {
    const pos = [], nrm = [], uvs = [], part = [], piv = [], idx = [];
    const pushV = (x, y, z, nx, ny, nz, u, v, p4, pv) => {
      pos.push(x, y, z); nrm.push(nx, ny, nz); uvs.push(u, v);
      part.push(p4[0], p4[1], p4[2], p4[3]); piv.push(pv[0], pv[1], pv[2]);
    };
    const appendGeo = (raw, uvFn, partFn, pivFn) => {
      const g = toNonIndexedClean(raw);
      const gp = g.attributes.position, gn = g.attributes.normal, n = gp.count;
      const baseIdx = pos.length / 3;
      for (let i = 0; i < n; i++) {
        const x = gp.getX(i), y = gp.getY(i), z = gp.getZ(i);
        const [u, v] = uvFn(x, y, z);
        pushV(x, y, z, gn.getX(i), gn.getY(i), gn.getZ(i), u, v, partFn(x, y, z), pivFn(x, y, z));
        idx.push(baseIdx + i);
      }
    };

    // Render order inside merged Clione geometry:
    // 1) Internal 3D Glowing Orange Visceral Core (Part = 4) first,
    // 2) Articulated Left & Right 3D Wing Blades (Part = 1 / 2) second,
    // 3) Outer 360-degree translucent glass body + buccal horns (Part = 0) last.
    const core = new THREE.SphereGeometry(0.095, 14, 12);
    core.scale(0.92, 1.85, 0.88);
    core.translate(0, 0.03, 0);
    appendGeo(core, () => [0.50, 0.55], () => [4, 0, 0, 0], () => [0, 0, 0]);

    for (let s = 0; s < 2; s++) {
      const sgn = s === 0 ? 1 : -1;
      const pivPt = [sgn * 0.095, 0.22, 0.0];
      const wg = new THREE.PlaneGeometry(0.36, 0.25, 10, 8);
      const wp = wg.attributes.position;
      for (let i = 0; i < wp.count; i++) {
        const lx = wp.getX(i), ly = wp.getY(i);
        const px = sgn === 1 ? (lx + 0.18) / 0.36 : (0.18 - lx) / 0.36; // 0 root -> 1 wingtip
        const taper = Math.sin(clamp(0.15 + px * 0.85, 0, 1) * Math.PI * 0.92);
        const wx = pivPt[0] + sgn * px * 0.36;
        const wy = pivPt[1] + ly * taper * 1.15 - px * 0.025;
        const wz = Math.sin(px * Math.PI) * 0.018;
        wp.setXYZ(i, wx, wy, wz);
      }
      wg.computeVertexNormals();
      appendGeo(wg, (x, y) => [
        clamp(0.50 + x, 0.02, 0.98), clamp(0.50 + y / profile.aspect, 0.56, 0.84),
      ], x => [sgn > 0 ? 1 : 2, clamp((Math.abs(x) - 0.095) / 0.36, 0, 1), sgn, 0], () => pivPt);
    }

    const cRings = [];
    for (let i = 0; i <= 24; i++) {
      const f = i / 24;
      const y = lerp(-0.62, 0.54, f);
      let r = 0.005;
      if (f < 0.72) r = 0.165 * Math.sin(Math.pow(f / 0.72, 0.72) * Math.PI * 0.94);
      else if (f < 0.80) r = 0.088; // neck constriction
      else r = 0.145 * Math.sin(clamp((f - 0.76) / 0.24, 0, 1) * Math.PI);
      cRings.push({ cx: 0, cy: y, cz: 0, rx: Math.max(0.004, r), ry: Math.max(0.004, r * 0.92) });
    }
    const bodyRaw = new THREE.BufferGeometry();
    const bp = [], bi = [];
    const nCR = cRings.length, rSeg = 18;
    for (let ir = 0; ir < nCR; ir++) {
      const { cy, rx, ry } = cRings[ir];
      for (let ia = 0; ia <= rSeg; ia++) {
        const th = (ia / rSeg) * Math.PI * 2;
        bp.push(Math.cos(th) * rx, cy, Math.sin(th) * ry);
      }
    }
    for (let ir = 0; ir < nCR - 1; ir++) {
      for (let ia = 0; ia < rSeg; ia++) {
        const a = ir * (rSeg + 1) + ia, b = a + 1, c = a + rSeg + 1, d = c + 1;
        bi.push(a, c, b, b, c, d);
      }
    }
    bodyRaw.setAttribute('position', new THREE.Float32BufferAttribute(bp, 3));
    bodyRaw.setIndex(bi);
    bodyRaw.computeVertexNormals();
    appendGeo(bodyRaw, (x, y) => [
      clamp(0.50 + x * 0.85, 0.36, 0.64),
      clamp(0.50 + y / profile.aspect, 0.04, 0.96),
    ], () => [0, 0, 0, 0], () => [0, 0, 0]);

    // Twin orange-tipped cephalic horns (buccal cones)
    for (const sgn of [-1, 1]) {
      const horn = new THREE.ConeGeometry(0.022, 0.11, 7);
      horn.rotateZ(-sgn * 0.14);
      horn.translate(sgn * 0.068, 0.56, 0.01);
      appendGeo(horn, (x, y) => [clamp(0.5 + x * 0.6, 0.4, 0.6), clamp(0.5 + y / profile.aspect, 0.86, 0.99)], () => [0, 0, 0, 0], () => [0, 0, 0]);
    }

    const geo = new THREE.BufferGeometry();
    geo.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3));
    geo.setAttribute('normal', new THREE.Float32BufferAttribute(nrm, 3));
    geo.setAttribute('uv', new THREE.Float32BufferAttribute(uvs, 2));
    geo.setAttribute('aPart', new THREE.Float32BufferAttribute(part, 4));
    geo.setAttribute('aPivot', new THREE.Float32BufferAttribute(piv, 3));
    geo.setIndex(idx);

    const mat = new THREE.ShaderMaterial({
      side: THREE.DoubleSide, fog: false, transparent: true, depthWrite: false,
      uniforms: { uTime: T, uMap: { value: clioneTex }, uSun: { value: SUN_DIR }, uSurf: { value: SURF } },
      vertexShader: `attribute float aFlapPhase; attribute float aFlapAmp; attribute vec4 aPart; attribute vec3 aPivot;
        uniform float uTime;
        varying vec2 vUv; varying vec3 vN; varying vec3 vWorld; varying vec4 vPart;
        void main(){
          vUv = uv; vPart = aPart;
          vec3 p = position; vec3 nLocal = normal;
          float ph = aFlapPhase;
          // 独立肩関節 (aPivot) を軸に 3D 翼足が羽ばたく (背腹スイープ + 8の字回旋 + 回内/回外ツイスト)
          if (aPart.x > 0.5 && aPart.x < 3.0) {
            float sgn = aPart.z;
            float dist01 = aPart.y;
            float sweep = sin(ph - dist01 * 0.45) * 0.72 * aFlapAmp - (1.0 - aFlapAmp) * 0.55;
            float yaw = cos(ph) * 0.24 * aFlapAmp;
            float twist = cos(ph - dist01 * 0.3) * 0.48 * aFlapAmp;
            vec3 rel = p - aPivot;
            // chord twist (Z roll/pitch around wing span X)
            float ct = cos(twist), st = sin(twist);
            rel = vec3(rel.x, rel.y * ct - rel.z * st, rel.y * st + rel.z * ct);
            nLocal = vec3(nLocal.x, nLocal.y * ct - nLocal.z * st, nLocal.y * st + nLocal.z * ct);
            // figure-8 vertical nod + clap-and-fling sweep around Y axis at shoulder
            float cy = cos(sgn * sweep), sy = sin(sgn * sweep);
            rel = vec3(rel.x * cy + rel.z * sy, rel.y + sin(ph * 2.0) * 0.032 * dist01 * aFlapAmp, -rel.x * sy + rel.z * cy);
            nLocal = vec3(nLocal.x * cy + nLocal.z * sy, nLocal.y, -nLocal.x * sy + nLocal.z * cy);
            rel.y += yaw * 0.06 * dist01;
            p = aPivot + rel;
          } else if (aPart.x < 0.5) {
            // 柔らかな尾端追従
            float tailZone = smoothstep(0.05, -0.60, p.y);
            p.x += sin(ph * 0.5 - p.y * 4.2) * 0.042 * tailZone * (0.3 + 0.7 * aFlapAmp);
          }
          vec4 wp = modelMatrix * instanceMatrix * vec4(p, 1.0);
          vWorld = wp.xyz;
          vN = normalize(mat3(modelMatrix) * mat3(instanceMatrix) * nLocal);
          gl_Position = projectionMatrix * viewMatrix * wp;
        }`,
      fragmentShader: `uniform sampler2D uMap; uniform vec3 uSun; uniform float uTime, uSurf;
        varying vec2 vUv; varying vec3 vN; varying vec3 vWorld; varying vec4 vPart;
        ${ABSORB_GLSL}
        void main(){
          vec4 texel = texture2D(uMap, vUv);
          vec3 n = normalize(vN); if (!gl_FrontFacing) n = -n;
          vec3 V = normalize(cameraPosition - vWorld);
          float ndv = clamp(dot(n, V), 0.0, 1.0);
          float rimGlass = pow(1.0 - ndv, 2.0);
          vec3 lit; float alpha;
          if (vPart.x > 3.5) {
            // 体内3D朱色内臓コア発光
            lit = vec3(1.0, 0.36, 0.08) * (0.85 + 0.45 * clamp(dot(n, uSun) * 0.5 + 0.5, 0.0, 1.0));
            alpha = 0.96;
          } else if (vPart.x < 0.5) {
            lit = mix(texel.rgb, vec3(0.55, 0.88, 1.0), rimGlass * 0.55) * (0.72 + 0.42 * clamp(dot(n, uSun) * 0.5 + 0.5, 0.0, 1.0));
            lit += vec3(0.48, 0.90, 1.0) * rimGlass * 0.65;
            alpha = clamp(0.32 + rimGlass * 0.58 + texel.a * 0.35, 0.25, 0.92);
          } else {
            alpha = clamp(texel.a * 1.15, 0.0, 1.0);
            if (alpha < 0.08) discard;
            lit = texel.rgb * (0.75 + 0.42 * clamp(dot(n, uSun) * 0.5 + 0.5, 0.0, 1.0)) + vec3(0.46, 0.90, 1.0) * rimGlass * 0.58;
          }
          lit = ${scatterFn}(lit, vWorld, cameraPosition, uSun);
          gl_FragColor = vec4(lit, alpha);
        }`
    });

    const N = 38;
    const mesh = new THREE.InstancedMesh(geo, mat, N);
    mesh.frustumCulled = false;
    const flapPhaseArr = new Float32Array(N);
    const flapAmpArr = new Float32Array(N);
    const flapPhaseAttr = new THREE.InstancedBufferAttribute(flapPhaseArr, 1);
    const flapAmpAttr = new THREE.InstancedBufferAttribute(flapAmpArr, 1);
    geo.setAttribute('aFlapPhase', flapPhaseAttr);
    geo.setAttribute('aFlapAmp', flapAmpAttr);
    scene.add(mesh);

    const cliones = Array.from({ length: N }, (_, i) => {
      const nearLead = i < 14, isHero = i === 0;
      const baseY = isHero ? 16.5 : (nearLead ? R(14.6, 19.6) : R(12.2, 20.4));
      return {
        cx: isHero ? 0.15 : (nearLead ? R(-3.0, 3.4) : R(-9.5, 9.5)),
        baseY, cz: isHero ? -3.1 : (nearLead ? R(-6.5, 0.5) : R(-10.0, 8.0)),
        radX: isHero ? 0.55 : R(0.45, 1.35), radZ: isHero ? 0.55 : R(0.45, 1.35),
        cycleLen: R(9.5, 13.5), cycleOff: isHero ? 0.12 : rand(), freq: R(1.25, 1.85),
        ph: R(0, 6.28), flapPhase: R(0, 6.28), amp: 1.0, yOff: isHero ? 0 : R(-0.25, 0.35),
        baseYaw: R(0, 6.28), scale: isHero ? 0.52 : R(0.34, 0.54),
        livePos: new THREE.Vector3(0.15, 16.5, -3.1),
      };
    });

    const dm = new THREE.Object3D();
    let prevT = -1;
    function update(t) {
      const dt = prevT < 0 ? 0.016 : Math.min(Math.max(t - prevT, 0), 0.1);
      prevT = t;
      cliones.forEach((cl, i) => {
        const uCyc = (t / cl.cycleLen + cl.cycleOff) % 1.0;
        let targetAmp;
        if (uCyc < 0.78) { targetAmp = 1.0; cl.flapPhase += dt * cl.freq * 6.28318; cl.yOff = Math.min(0.55, cl.yOff + dt * 0.09); }
        else { targetAmp = 0.10; cl.flapPhase += dt * 0.9; cl.yOff = Math.max(-0.45, cl.yOff - dt * 0.16); }
        cl.amp += (targetAmp - cl.amp) * (1 - Math.exp(-dt * 4.5));
        const bob = Math.sin(cl.flapPhase * 2.0) * 0.026 * cl.amp;
        const ax = t * 0.14 + cl.ph, az = t * 0.11 + cl.ph;
        const px = cl.cx + Math.sin(ax) * cl.radX, pz = cl.cz + Math.cos(az) * cl.radZ;
        const py = clamp(cl.baseY + cl.yOff + bob, 11.2, 20.6);
        const tiltZ = clamp(-Math.cos(ax) * 0.14 * cl.radX * 0.28, -0.14, 0.14);
        const tiltX = clamp(-Math.sin(az) * 0.11 * cl.radZ * 0.28, -0.14, 0.14);
        dm.position.set(px, py, pz);
        dm.rotation.set(tiltX, cl.baseYaw + Math.sin(t * 0.18 + cl.ph) * 0.55, tiltZ);
        dm.scale.setScalar(cl.scale);
        dm.updateMatrix();
        mesh.setMatrixAt(i, dm.matrix);
        cl.livePos.copy(dm.position);
        flapPhaseArr[i] = cl.flapPhase; flapAmpArr[i] = cl.amp;
      });
      flapPhaseAttr.needsUpdate = true; flapAmpAttr.needsUpdate = true; mesh.instanceMatrix.needsUpdate = true;
    }
    update(0);
    return { update, getAnchorPos(out) { return out.copy(cliones[0].livePos); } };
  }

  // ================================================================ RIG 6 (Vol.02): 12-BONE SKINNED GREEN SEA TURTLE
  function createRiggedSeaTurtles(turtleTex) {
    // 12 Bones: B0 Body, B1 Neck, B2 Head, B3/B4/B5 L-Front(Shoulder, Elbow, Tip), B6/B7/B8 R-Front, B9 L-Rear, B10 R-Rear, B11 Tail
    const parts = [];
    // 1. 3D Domed Carapace + Pale Plastron (B0)
    const shell = new THREE.SphereGeometry(0.32, 24, 14);
    const sp = shell.attributes.position;
    for (let i = 0; i < sp.count; i++) {
      let x = sp.getX(i), y = sp.getY(i), z = sp.getZ(i);
      z *= 1.18 * (1.0 - 0.14 * smoothEnd(z));
      x *= 0.88 * (1.0 - 0.18 * smoothEnd(z));
      y = y >= 0 ? y * 0.34 + 0.01 : y * 0.14 - 0.01;
      sp.setXYZ(i, x, y, z);
    }
    function smoothEnd(z) { return clamp((-z) / 0.34, 0, 1); }
    shell.computeVertexNormals();
    const ivory = new THREE.Color(0xe6dec2);
    parts.push(prepSkinnedGeo(shell, () => [0, 1.0], (_x, y, _z, _u, _v, c) => {
      if (y < -0.012) c.copy(ivory); else c.setHex(0xffffff);
    }, (x, _y, z) => [clamp(0.42 + z * 1.15, 0.10, 0.75), clamp(0.50 + x * 1.25, 0.16, 0.84)]));

    // 2. Articulated Neck & Head (B1 -> B2)
    const neckR = [
      { cx: 0, cy: -0.005, cz: 0.30, rx: 0.055, ry: 0.048 },
      { cx: 0, cy: 0.015, cz: 0.41, rx: 0.048, ry: 0.044 },
      { cx: 0, cy: 0.022, cz: 0.50, rx: 0.054, ry: 0.052 },
      { cx: 0, cy: 0.014, cz: 0.58, rx: 0.032, ry: 0.032 },
    ];
    parts.push(prepSkinnedGeo(buildLoftedTube(neckR, 12, false, true), (_x, _y, z) => {
      const w = s01(0.32, 0.46, z);
      return [1, 1 - w, 2, w];
    }, null, (_x, y, z) => [clamp(0.78 + (z - 0.30) * 0.72, 0.78, 0.98), clamp(0.50 + y * 2.0, 0.42, 0.58)]));
    for (const sgn of [-1, 1]) {
      const eye = new THREE.SphereGeometry(0.014, 8, 6);
      eye.translate(sgn * 0.036, 0.030, 0.53);
      parts.push(prepSkinnedGeo(eye, () => [2, 1.0], (_x, _y, _z, _u, _v, c) => c.setHex(0x101012), () => [0.92, 0.52]));
    }

    // 3. 3-Bone Wing-Oar Front Flippers (B3..5 Left +X, B6..8 Right -X) — keep positive-determinant winding
    for (let s = 0; s < 2; s++) {
      const sgn = s === 0 ? 1 : -1;
      const b0 = s === 0 ? 3 : 6;
      const fg = new THREE.BoxGeometry(0.42, 0.022, 0.13, 12, 1, 2);
      const fp = fg.attributes.position;
      for (let i = 0; i < fp.count; i++) {
        const lx = fp.getX(i), y0 = fp.getY(i), z0 = fp.getZ(i);
        const f = sgn > 0 ? clamp((lx + 0.21) / 0.42, 0, 1) : clamp((0.21 - lx) / 0.42, 0, 1);
        const chord = 0.65 * Math.sin(clamp(0.2 + f * 0.78, 0, 1) * Math.PI);
        const sweepZ = 0.22 + f * 0.08 - f * f * 0.24;
        fp.setXYZ(i, sgn * (0.20 + f * 0.42), y0 * (1 - f * 0.45), sweepZ + z0 * chord);
      }
      fg.computeVertexNormals();
      parts.push(prepSkinnedGeo(fg, x => {
        const f = clamp((Math.abs(x) - 0.20) / 0.42, 0, 1);
        if (f < 0.5) { const w = s01(0, 0.5, f); return [b0, 1 - w, b0 + 1, w]; }
        const w = s01(0.5, 1.0, f); return [b0 + 1, 1 - w, b0 + 2, w];
      }, null, (x, _y, z) => [clamp(0.65 + (z - 0.15) * 0.7, 0.52, 0.76), clamp(0.5 + x * 0.72, 0.04, 0.96)]));
    }
    // Rear Steering Flippers (B9, B10) + Tail (B11)
    for (let s = 0; s < 2; s++) {
      const sgn = s === 0 ? 1 : -1;
      const hb = s === 0 ? 9 : 10;
      const rg = new THREE.BoxGeometry(0.14, 0.018, 0.18, 4, 1, 4);
      const rp = rg.attributes.position;
      for (let i = 0; i < rp.count; i++) {
        const x0 = rp.getX(i), y0 = rp.getY(i), z0 = rp.getZ(i);
        const f = clamp((0.09 - z0) / 0.18, 0, 1);
        rp.setXYZ(i, sgn * (0.14 + f * 0.10) + x0 * (0.5 + 0.5 * f), -0.01 + y0 * (1 - f * 0.3), -0.32 - f * 0.18);
      }
      rg.computeVertexNormals();
      parts.push(prepSkinnedGeo(rg, () => [hb, 1.0], null, (x, _y, z) => [clamp(0.10 + (z + 0.50) * 0.5, 0.03, 0.18), clamp(0.5 + x * 1.1, 0.16, 0.84)]));
    }
    const tg = new THREE.ConeGeometry(0.022, 0.12, 6);
    tg.rotateX(-Math.PI / 2); tg.translate(0, -0.01, -0.44);
    parts.push(prepSkinnedGeo(tg, () => [11, 1.0], null, () => [0.08, 0.50]));

    const turtleGeo = mergeGeometries(parts);
    const turtleMat = makeSkinnedUnderwaterMat({
      key: 'ker_turtle_skinned', map: turtleTex, roughness: 0.36, metalness: 0.05, envMapIntensity: 0.58,
      rimCol: [0.56, 0.86, 0.78], rimStrength: 0.22,
    });

    function buildTurtleRig() {
      const bones = [];
      const b0 = new THREE.Bone(); bones.push(b0); // 0 Body
      const b1 = new THREE.Bone(); b1.position.set(0, 0.005, 0.32); b0.add(b1); bones.push(b1); // 1 Neck
      const b2 = new THREE.Bone(); b2.position.set(0, 0.015, 0.14); b1.add(b2); bones.push(b2); // 2 Head
      const b3 = new THREE.Bone(); b3.position.set(0.20, 0, 0.22); b0.add(b3); bones.push(b3); // 3 L-Sh
      const b4 = new THREE.Bone(); b4.position.set(0.18, 0, 0.02); b3.add(b4); bones.push(b4); // 4 L-Elb
      const b5 = new THREE.Bone(); b5.position.set(0.16, 0, -0.10); b4.add(b5); bones.push(b5); // 5 L-Tip
      const b6 = new THREE.Bone(); b6.position.set(-0.20, 0, 0.22); b0.add(b6); bones.push(b6); // 6 R-Sh
      const b7 = new THREE.Bone(); b7.position.set(-0.18, 0, 0.02); b6.add(b7); bones.push(b7); // 7 R-Elb
      const b8 = new THREE.Bone(); b8.position.set(-0.16, 0, -0.10); b7.add(b8); bones.push(b8); // 8 R-Tip
      const b9 = new THREE.Bone(); b9.position.set(0.14, -0.01, -0.32); b0.add(b9); bones.push(b9); // 9 L-Rear
      const b10 = new THREE.Bone(); b10.position.set(-0.14, -0.01, -0.32); b0.add(b10); bones.push(b10); // 10 R-Rear
      const b11 = new THREE.Bone(); b11.position.set(0, -0.01, -0.38); b0.add(b11); bones.push(b11); // 11 Tail
      const mesh = new THREE.SkinnedMesh(turtleGeo, turtleMat);
      mesh.frustumCulled = false; mesh.add(b0); mesh.updateMatrixWorld(true);
      mesh.bind(new THREE.Skeleton(bones));
      scene.add(mesh);
      return { mesh, bones };
    }

    const routes = [
      t => new THREE.Vector3(-0.6 + Math.sin(t * 0.065) * 4.2, 3.5 + Math.sin(t * 0.14) * 0.9, 13.0 + Math.cos(t * 0.058) * 3.2),
      t => new THREE.Vector3(-9.5 + Math.sin(t * 0.042 + 2.1) * 7.5, 7.6 + Math.sin(t * 0.11 + 1.0) * 2.6, -5.5 + Math.cos(t * 0.038 + 2.1) * 7.0),
      t => new THREE.Vector3(6.5 + Math.sin(t * 0.046 + 4.2) * 7.0, 9.2 + Math.sin(t * 0.13 + 2.2) * 3.0, 3.0 + Math.cos(t * 0.042 + 4.2) * 8.5),
    ];
    const turtles = routes.map((fn, i) => ({
      fn, scale: R(1.18, 1.48), phase: R(0, 1), strokePh: R(0, 6.28),
      dir: new THREE.Vector3(1, 0, 0), livePos: new THREE.Vector3(), rig: buildTurtleRig(),
    }));

    const p0 = new THREE.Vector3(), p1 = new THREE.Vector3(), dVec = new THREE.Vector3(), lookT = new THREE.Vector3();
    let prevT = -1;
    function update(t) {
      const dt = prevT < 0 ? 0.016 : Math.min(Math.max(t - prevT, 0), 0.1);
      prevT = t;
      turtles.forEach((tu, i) => {
        p0.copy(tu.fn(t)); p1.copy(tu.fn(t + 0.18));
        const minH = floorH(p0.x, p0.z) + 1.4;
        if (p0.y < minH) p0.y = minH;
        if (p1.y < minH) p1.y = minH;
        dVec.subVectors(p1, p0);
        if (dVec.lengthSq() > 1e-8) tu.dir.lerp(dVec.normalize(), 0.08).normalize();
        const { mesh, bones } = tu.rig;
        mesh.position.copy(p0);
        mesh.lookAt(lookT.copy(p0).add(tu.dir));
        mesh.scale.setScalar(tu.scale);
        tu.livePos.copy(p0);

        // Figure-8 underwater-flight powerstroke + relaxed glide
        const glideCyc = (t * 0.12 + tu.phase) % 1.0;
        const amp = glideCyc < 0.72 ? 1.0 : 0.18;
        tu.strokePh += dt * (glideCyc < 0.72 ? 2.6 : 0.8);
        const ph = tu.strokePh;
        const fl = Math.sin(ph) * 0.55 * amp;
        const sw = Math.cos(ph) * 0.24 * amp;
        const feath = Math.cos(ph) * 0.30 * amp;
        bones[3].rotation.set(feath, -sw, fl);
        bones[4].rotation.set(0, -sw * 0.4, Math.sin(ph - 0.5) * 0.35 * amp);
        bones[5].rotation.z = Math.sin(ph - 1.0) * 0.25 * amp;
        bones[6].rotation.set(feath, sw, -fl);
        bones[7].rotation.set(0, sw * 0.4, -Math.sin(ph - 0.5) * 0.35 * amp);
        bones[8].rotation.z = -Math.sin(ph - 1.0) * 0.25 * amp;
        // Head look & rear rudder flippers
        bones[1].rotation.set(Math.sin(t * 0.7 + i) * 0.08, Math.sin(t * 0.45 + i * 2) * 0.18, 0);
        bones[2].rotation.y = Math.sin(t * 0.5 + i) * 0.14;
        bones[9].rotation.set(Math.sin(ph - 1.2) * 0.15 * amp, 0, 0);
        bones[10].rotation.set(Math.sin(ph - 1.2) * 0.15 * amp, 0, 0);
      });
    }
    update(0);
    return { update, getAnchorPos(out) { return out.copy(turtles[0].livePos); } };
  }

  // ================================================================ RIG 7 (Vol.02): 17-BONE SKINNED SPOTTED EAGLE RAY
  function createRiggedEagleRays(rayTex) {
    // 17 Bones: B0 Body/Head, B1..B4 L-Wing, B5..B8 R-Wing, B9..B13 WhipTail, B14 L-Pelvic, B15 R-Pelvic, B16 Snout
    const parts = [];
    // Diamond winged disc (segX=28 span -0.44..+0.44, segZ=18 body -0.18..+0.34)
    const dg = new THREE.BoxGeometry(0.88, 0.068, 0.48, 28, 2, 16);
    const dp = dg.attributes.position;
    for (let i = 0; i < dp.count; i++) {
      const x0 = dp.getX(i), y0 = dp.getY(i), z0 = dp.getZ(i);
      const ax = Math.abs(x0) / 0.44; // 0 center -> 1 wingtip
      const bodyFall = Math.exp(-ax * ax * 3.8);
      const chord = lerp(0.48, 0.09, Math.pow(ax, 0.85));
      const sweepZ = 0.08 - ax * 0.16;
      const thickY = (0.045 * bodyFall + 0.008 * (1 - ax * 0.65));
      const zBell = Math.sin(clamp((z0 + 0.24) / 0.48, 0, 1) * Math.PI);
      dp.setXYZ(i, x0, (y0 / 0.034) * thickY * zBell, sweepZ + (z0 / 0.48) * chord);
    }
    dg.computeVertexNormals();
    const whiteBelly = new THREE.Color(0xf2f6f8);
    parts.push(prepSkinnedGeo(dg, x => {
      const ax = Math.abs(x);
      if (ax < 0.09) return [0, 1.0];
      const base = x > 0 ? 1 : 5;
      const seg = clamp((ax - 0.09) / 0.35, 0, 1) * 3.0;
      const k = Math.min(2, Math.floor(seg)), w = s01(0, 1, seg - k);
      return [base + k, 1 - w, base + k + 1, w];
    }, (_x, y, _z, _u, _v, c) => {
      if (y < -0.002) c.copy(whiteBelly); else c.setHex(0xffffff);
    }, (x, _y, z) => [clamp(0.68 + z * 0.62, 0.44, 0.92), clamp(0.50 + (x / 0.88) * 0.96, 0.02, 0.98)]));

    // Distinct 3D Duck-Bill Cephalic Snout (B16) + Lateral Eyes (B0)
    const snout = new THREE.SphereGeometry(0.068, 12, 8);
    snout.scale(0.85, 0.55, 1.35); snout.translate(0, 0.012, 0.30);
    parts.push(prepSkinnedGeo(snout, () => [16, 1.0], (_x, y, _z, _u, _v, c) => (y < -0.004 ? c.copy(whiteBelly) : c.setHex(0xffffff)), (_x, _y, z) => [clamp(0.85 + (z - 0.22) * 0.8, 0.85, 0.99), 0.50]));
    for (const sgn of [-1, 1]) {
      const eye = new THREE.SphereGeometry(0.018, 8, 6);
      eye.translate(sgn * 0.056, 0.028, 0.24);
      parts.push(prepSkinnedGeo(eye, () => [0, 1.0], (_x, _y, _z, _u, _v, c) => c.setHex(0x0c0f12), () => [0.89, 0.56]));
      // Pelvic fins (B14, B15)
      const pv = new THREE.BoxGeometry(0.09, 0.014, 0.11);
      pv.translate(sgn * 0.07, -0.008, -0.17);
      parts.push(prepSkinnedGeo(pv, () => [sgn > 0 ? 14 : 15, 1.0], null, (x, _y, z) => [clamp(0.45 + z * 0.5, 0.40, 0.52), clamp(0.50 + x, 0.35, 0.65)]));
    }

    // 5-Bone Articulated Whip Tail (B9..B13) extending aft z = -0.14 -> -0.66
    const tRings = [];
    for (let i = 0; i <= 14; i++) {
      const f = i / 14;
      const r = lerp(0.018, 0.0025, Math.pow(f, 0.75));
      tRings.push({ cx: 0, cy: 0, cz: lerp(-0.14, -0.66, f), rx: r, ry: r });
    }
    parts.push(prepSkinnedGeo(buildLoftedTube(tRings, 8, false, true), (_x, _y, z) => {
      const f = clamp((-0.14 - z) / 0.52, 0, 1) * 4.0;
      const k = Math.min(3, Math.floor(f)), w = s01(0, 1, f - k);
      return [9 + k, 1 - w, 10 + k, w];
    }, (_x, _y, _z, _u, _v, c) => c.setHex(0x161a1e), () => [0.22, 0.50]));

    const rayGeo = mergeGeometries(parts);
    const rayMat = makeSkinnedUnderwaterMat({
      key: 'ker_ray_skinned', map: rayTex, roughness: 0.34, metalness: 0.05, envMapIntensity: 0.58,
      rimCol: [0.58, 0.88, 1.0], rimStrength: 0.24,
    });

    function buildRayRig() {
      const bones = [];
      const b0 = new THREE.Bone(); bones.push(b0); // 0 Body
      for (const sgn of [1, -1]) {
        let p = b0;
        for (let k = 0; k < 4; k++) {
          const b = new THREE.Bone();
          b.position.set(k === 0 ? sgn * 0.09 : sgn * 0.088, 0, k === 0 ? 0.02 : -0.02);
          p.add(b); bones.push(b); p = b;
        }
      } // B1..4 (L), B5..8 (R)
      let tp = b0;
      for (let k = 0; k < 5; k++) {
        const b = new THREE.Bone(); b.position.set(0, 0, k === 0 ? -0.14 : -0.104);
        tp.add(b); bones.push(b); tp = b;
      } // B9..13 Tail
      const b14 = new THREE.Bone(); b14.position.set(0.07, -0.008, -0.14); b0.add(b14); bones.push(b14);
      const b15 = new THREE.Bone(); b15.position.set(-0.07, -0.008, -0.14); b0.add(b15); bones.push(b15);
      const b16 = new THREE.Bone(); b16.position.set(0, 0.005, 0.26); b0.add(b16); bones.push(b16);
      const mesh = new THREE.SkinnedMesh(rayGeo, rayMat);
      mesh.frustumCulled = false; mesh.add(b0); mesh.updateMatrixWorld(true);
      mesh.bind(new THREE.Skeleton(bones));
      scene.add(mesh);
      return { mesh, bones };
    }

    const rays = Array.from({ length: 3 }, (_, i) => ({
      off: new THREE.Vector3((i - 1) * 1.8, (i - 1) * 0.6, -Math.abs(i - 1) * 1.4),
      scale: R(1.75, 2.25), phase: i * 1.6, dir: new THREE.Vector3(0, 0, 1),
      livePos: new THREE.Vector3(), rig: buildRayRig(),
    }));
    const path = (t, o) => o.set(19.5 + Math.sin(t * 0.05) * 4.5, 5.2 + Math.sin(t * 0.09) * 2.0, -3.5 + Math.cos(t * 0.042) * 11.5);
    const p0 = new THREE.Vector3(), p1 = new THREE.Vector3(), p2 = new THREE.Vector3();
    const dVec = new THREE.Vector3(), lookT = new THREE.Vector3(), leftV = new THREE.Vector3(), upV = new THREE.Vector3(0, 1, 0);

    function update(t) {
      rays.forEach(r => {
        path(t, p0).add(r.off); path(t + 0.2, p1).add(r.off); path(t + 0.4, p2).add(r.off);
        dVec.subVectors(p1, p0);
        if (dVec.lengthSq() > 1e-8) r.dir.lerp(dVec.normalize(), 0.07).normalize();
        leftV.crossVectors(upV, r.dir).normalize();
        const turnBank = clamp(leftV.dot(p2.sub(p1).normalize().sub(r.dir)) * 4.0, -0.35, 0.35);

        const { mesh, bones } = r.rig;
        mesh.position.copy(p0);
        mesh.lookAt(lookT.copy(p0).add(r.dir));
        mesh.rotateZ(-turnBank);
        mesh.scale.setScalar(r.scale);
        r.livePos.copy(p0);

        const ph = t * 2.5 + r.phase;
        for (let k = 0; k < 4; k++) {
          const wv = Math.sin(ph - k * 0.72) * (0.20 + k * 0.04);
          bones[1 + k].rotation.z = wv;
          bones[5 + k].rotation.z = -wv;
        }
        for (let k = 0; k < 5; k++) {
          bones[9 + k].rotation.set(Math.sin(ph - 1.1 - k * 0.65) * 0.14, Math.cos(ph * 0.6 - k * 0.5) * 0.06, 0);
        }
        bones[16].rotation.y = -turnBank * 0.35;
      });
    }
    update(0);
    return { update, getAnchorPos(out) { return path(T.value, out); } };
  }

  // ================================================================ RIG 8 (Vol.01): 21-BONE SKINNED BIGFIN REEF SQUID
  function createRiggedSquids(squidTex) {
    // 21 Bones: B0 Head Core(0.16), B1..B4 Mantle & Fin Spine(-0.02 -> -0.44), B5..B12 8 Short Arms, B13..B16 4 Arm Tips, B17..B20 2x2 Tentacles
    const parts = [];
    // 1. Streamlined Conical 3D Mantle (z = +0.12 down to -0.46)
    const sqRings = [];
    for (let i = 0; i <= 18; i++) {
      const f = i / 18; // 0 tip(-0.46) -> 1 collar(+0.12)
      const z = lerp(-0.46, 0.12, f);
      const r = 0.068 * Math.pow(Math.sin(Math.pow(f, 0.6) * Math.PI * 0.56), 0.85);
      sqRings.push({ cx: 0, cy: 0, cz: z, rx: Math.max(0.004, r * 1.04), ry: Math.max(0.004, r * 0.92) });
    }
    const skinMantle = (_x, _y, z) => {
      const f = clamp((0.12 - z) / 0.58, 0, 1) * 3.0;
      const k = Math.min(2, Math.floor(f)), w = s01(0, 1, f - k);
      return [1 + k, 1 - w, 2 + k, w];
    };
    parts.push(prepSkinnedGeo(buildLoftedTube(sqRings, 16, true, true), skinMantle, null, (_x, y, z) => [
      clamp(0.03 + (z + 0.46) / 0.58 * 0.56, 0.03, 0.60), clamp(0.50 + y * 2.2, 0.32, 0.68),
    ]));
    // 2. Continuous 3D Lateral Ribbon Fins (エンペラ) around mantle edges
    for (const sgn of [-1, 1]) {
      const fin = new THREE.PlaneGeometry(0.14, 0.50, 5, 16);
      fin.rotateX(Math.PI / 2);
      const fp = fin.attributes.position;
      for (let i = 0; i < fp.count; i++) {
        const x0 = fp.getX(i), z0 = fp.getZ(i);
        const fx = (x0 + 0.07) / 0.14;
        const px = sgn > 0 ? fx : 1 - fx;
        const fz = (z0 + 0.25) / 0.50; // 0 tip -> 1 front
        const envF = Math.sin(Math.pow(clamp(fz, 0, 1), 0.7) * Math.PI);
        fp.setXYZ(i, sgn * (0.042 + px * 0.135 * envF), Math.sin(px * Math.PI) * 0.006, -0.44 + fz * 0.52);
      }
      fin.computeVertexNormals();
      parts.push(prepSkinnedGeo(fin, skinMantle, null, (x, _y, z) => [
        clamp(0.03 + (z + 0.44) / 0.56 * 0.55, 0.03, 0.58), clamp(0.50 + x * 2.1, 0.04, 0.96),
      ]));
    }
    // 3. Head + Emerald Glowing Eyes (B0)
    const headG = new THREE.SphereGeometry(0.056, 14, 10);
    headG.scale(1.1, 0.9, 1.3); headG.translate(0, 0, 0.17);
    parts.push(prepSkinnedGeo(headG, () => [0, 1.0], null, (_x, y, z) => [clamp(0.62 + (z - 0.12) * 1.1, 0.60, 0.76), clamp(0.5 + y * 2.2, 0.36, 0.64)]));
    for (const sgn of [-1, 1]) {
      const eye = new THREE.SphereGeometry(0.022, 10, 8);
      eye.translate(sgn * 0.048, 0.008, 0.175);
      parts.push(prepSkinnedGeo(eye, () => [0, 1.0], (_x, _y, _z, _u, _v, c) => c.setHex(0x16b872), () => [0.68, 0.68]));
    }
    // 4. 8 Articulated Short Arms + 2 Longer Hunting Tentacles (+Z = 0.21..0.52)
    for (let a = 0; a < 8; a++) {
      const ang = (a / 8) * Math.PI * 2 + 0.2;
      const sx = Math.cos(ang) * 0.028, sy = Math.sin(ang) * 0.024;
      const ar = [0, 1, 2, 3, 4].map(k => {
        const f = k / 4;
        return { cx: sx, cy: sy, cz: 0.21 + f * 0.20, rx: 0.011 * (1 - f * 0.72), ry: 0.011 * (1 - f * 0.72) };
      });
      const baseB = 5 + a;
      const tipB = a < 4 ? (13 + a) : baseB;
      parts.push(prepSkinnedGeo(buildLoftedTube(ar, 6, false, true), (_x, _y, z) => {
        const f = clamp((z - 0.21) / 0.20, 0, 1);
        return f < 0.5 ? [0, 1 - f * 2, baseB, f * 2] : [baseB, 1 - (f - 0.5) * 2, tipB, (f - 0.5) * 2];
      }, null, (_x, _y, z) => [clamp(0.75 + (z - 0.21) * 1.0, 0.74, 0.96), 0.50]));
    }
    for (let tI = 0; tI < 2; tI++) {
      const sgn = tI === 0 ? 1 : -1;
      const bBase = tI === 0 ? 17 : 19, bTip = bBase + 1;
      const tr = [0, 1, 2, 3, 4, 5].map(k => {
        const f = k / 5;
        return { cx: sgn * 0.026, cy: -0.014, cz: 0.21 + f * 0.30, rx: (0.008 + (f > 0.75 ? 0.007 : 0)) * (1 - f * 0.45), ry: 0.007 };
      });
      parts.push(prepSkinnedGeo(buildLoftedTube(tr, 6, false, true), (_x, _y, z) => {
        const f = clamp((z - 0.21) / 0.30, 0, 1);
        return f < 0.55 ? [bBase, 1 - f / 0.55, bTip, f / 0.55] : [bTip, 1.0];
      }, null, () => [0.92, 0.50]));
    }

    const squidGeo = mergeGeometries(parts);
    const squidMat = makeSkinnedUnderwaterMat({
      key: 'gen_squid_skinned', map: squidTex, roughness: 0.30, metalness: 0.06, envMapIntensity: 0.65,
      side: THREE.DoubleSide, rimCol: [0.42, 0.88, 0.96], rimStrength: 0.38, hasChroma: true,
    });
    const chromaU = squidMat.userData.chromaUniform;

    function buildSquidRig() {
      const bones = [];
      const b0 = new THREE.Bone(); b0.position.set(0, 0, 0.16); bones.push(b0); // 0 Head
      for (let k = 0; k < 4; k++) {
        const b = new THREE.Bone(); b.position.set(0, 0, k === 0 ? -0.14 : -0.13);
        (k === 0 ? b0 : bones[bones.length - 1]).add(b); bones.push(b);
      } // 1..4 Mantle
      for (let a = 0; a < 8; a++) {
        const ang = (a / 8) * Math.PI * 2 + 0.2;
        const b = new THREE.Bone(); b.position.set(Math.cos(ang) * 0.028, Math.sin(ang) * 0.024, 0.05);
        b0.add(b); bones.push(b);
      } // 5..12 Arms base
      for (let a = 0; a < 4; a++) {
        const b = new THREE.Bone(); b.position.set(0, 0, 0.11);
        bones[5 + a].add(b); bones.push(b);
      } // 13..16 Arm tips
      for (let tI = 0; tI < 2; tI++) {
        const sgn = tI === 0 ? 1 : -1;
        const bt = new THREE.Bone(); bt.position.set(sgn * 0.026, -0.014, 0.05); b0.add(bt); bones.push(bt);
        const bt2 = new THREE.Bone(); bt2.position.set(0, 0, 0.16); bt.add(bt2); bones.push(bt2);
      } // 17..20 Long feeding tentacles
      const mesh = new THREE.SkinnedMesh(squidGeo, squidMat);
      mesh.frustumCulled = false; mesh.add(b0); mesh.updateMatrixWorld(true);
      mesh.bind(new THREE.Skeleton(bones));
      scene.add(mesh);
      return { mesh, bones };
    }

    const squids = Array.from({ length: 7 }, (_, i) => ({
      off: new THREE.Vector3((i - 3) * 0.85 + R(-0.2, 0.2), R(-0.5, 0.5), -Math.abs(i - 3) * 0.65 + R(-0.2, 0.2)),
      scale: R(0.68, 0.92), phase: rand() * 6.28, dir: new THREE.Vector3(1, 0, 0), livePos: new THREE.Vector3(),
      rig: buildSquidRig(),
    }));
    const path = (t, out) => out.set(Math.sin(t * 0.048) * 15 + 0.5, 5.2 + Math.sin(t * 0.12) * 0.9, Math.cos(t * 0.042) * 10 - 6.5);
    const tmpA = new THREE.Vector3(), tmpB = new THREE.Vector3(), tmpC = new THREE.Vector3();

    function update(t) {
      let maxC = 0.4;
      squids.forEach((sq, i) => {
        path(t, tmpA).add(sq.off); path(t + 0.15, tmpB).add(sq.off);
        tmpC.subVectors(tmpB, tmpA);
        if (tmpC.lengthSq() > 1e-8) sq.dir.lerp(tmpC.normalize(), 0.08).normalize();
        const { mesh, bones } = sq.rig;
        mesh.position.copy(tmpA);
        mesh.lookAt(tmpC.copy(tmpA).add(sq.dir));
        mesh.scale.setScalar(sq.scale);
        sq.livePos.copy(tmpA);

        // Mantle jet-pulse breathing + undulating ribbon fins + tentacle hunting reach
        const cyc = (t * 0.25 + sq.phase * 0.15) % 1.0;
        const pulse = cyc < 0.25 ? Math.sin((cyc / 0.25) * Math.PI) : -0.15 * Math.sin(t * 2.0 + sq.phase);
        maxC = Math.max(maxC, 0.35 + Math.max(0, pulse) * 0.65);
        for (let k = 1; k <= 4; k++) {
          const sR = 1.0 - pulse * 0.14;
          bones[k].scale.set(sR, sR, 1.0 + pulse * 0.06);
          bones[k].rotation.y = Math.sin(t * 4.5 + sq.phase - k * 0.7) * 0.06;
        }
        for (let a = 0; a < 8; a++) {
          const ph = t * 2.4 + sq.phase + a * 0.7;
          bones[5 + a].rotation.set(Math.sin(ph) * 0.14, Math.cos(ph * 0.8) * 0.10, 0);
          if (a < 4) bones[13 + a].rotation.x = Math.sin(ph - 0.8) * 0.16;
        }
        for (let tI = 0; tI < 2; tI++) {
          const bB = 17 + tI * 2;
          const ph = t * 2.8 + sq.phase + tI * 1.4;
          bones[bB].rotation.set(Math.sin(ph) * 0.18, Math.cos(ph * 0.7) * 0.12, 0);
          bones[bB + 1].rotation.set(Math.sin(ph - 0.9) * 0.24, Math.cos(ph - 0.5) * 0.16, 0);
        }
      });
      if (chromaU) chromaU.value = maxC;
    }
    update(0);
    return { update, getAnchorPos(out) { return path(T.value, out); } };
  }

  // ================================================================ RIG 9 (Vol.04): 3D GIANT SPIDER CRAB (タカアシガニ) + 8-LEG IK
  function createRiggedSpiderCrabs(crabTex, _profile, rayHeight, surfaceAt, slopeRocks) {
    // 1. Pear-shaped spiny carapace (u: 0.25..0.52, v: 0.34..0.66 of takaashigani.png)
    const caraRaw = new THREE.IcosahedronGeometry(0.17, 3);
    const cp = caraRaw.attributes.position;
    for (let i = 0; i < cp.count; i++) {
      let x = cp.getX(i), y = cp.getY(i), z = cp.getZ(i);
      const zn = clamp((z + 0.17) / 0.34, 0, 1);
      const pearW = lerp(1.06, 0.58, Math.pow(zn, 1.35));
      x *= pearW;
      z *= 1.18;
      if (y > 0) {
        const bump = 0.012 * Math.sin(x * 36.0) * Math.cos(z * 32.0);
        y = y * 0.44 + 0.014 + bump;
      } else {
        y = y * 0.16 - 0.008;
      }
      cp.setXYZ(i, x, y, z);
    }
    caraRaw.computeVertexNormals();
    const caraParts = [prepRigidGeo(caraRaw, null, (x, _y, z) => [
      clamp(0.385 + z * 0.62, 0.25, 0.52),
      clamp(0.50 + x * 0.85, 0.34, 0.66),
    ])];

    // Twin rostrum horns + stalked eyes + dorsal tubercles
    for (const sgn of [-1, 1]) {
      const horn = new THREE.ConeGeometry(0.012, 0.055, 6);
      horn.rotateX(Math.PI / 2);
      horn.rotateY(sgn * 0.16);
      horn.translate(sgn * 0.018, 0.015, 0.205);
      caraParts.push(prepRigidGeo(horn, (_x, _y, _z, _u, _v, c) => c.setHex(0xe85a22), () => [0.50, 0.50]));
      const eye = new THREE.SphereGeometry(0.011, 8, 6);
      eye.translate(sgn * 0.030, 0.032, 0.178);
      caraParts.push(prepRigidGeo(eye, (_x, _y, _z, _u, _v, c) => c.setHex(0x161214), () => [0.49, 0.50]));
    }
    const caraGeo = mergeGeometries(caraParts);

    // 2. Ultra-long slender banded spider-crab limb segments (+Z 0 -> L)
    const mkSpiderSeg = (r0, r1, L, isTip = false) => {
      const g = new THREE.CylinderGeometry(r1, r0, L, 8, 6);
      g.rotateX(Math.PI / 2);
      g.translate(0, 0, L * 0.5);
      return prepRigidGeo(g, (_x, _y, z, _u, _v, c) => {
        const band = 0.5 + 0.5 * Math.sin((z / L) * 18.0);
        if (isTip && z > L * 0.84) c.setHex(0xb85020);
        else c.setRGB(lerp(1.0, 0.96, band), lerp(0.88, 0.42, band), lerp(0.76, 0.22, band));
      }, () => [0.40, 0.50]);
    };
    const L1 = 0.54, L2 = 0.68;
    const merusGeo = mkSpiderSeg(0.019, 0.015, L1, false);
    const lowerLegGeo = mkSpiderSeg(0.014, 0.005, L2, true);
    const clawArmGeo = mkSpiderSeg(0.018, 0.016, 0.36, false);
    const clawForeGeo = mkSpiderSeg(0.016, 0.015, 0.30, false);
    const palmGeo = (() => {
      const g = new THREE.CylinderGeometry(0.018, 0.015, 0.16, 8, 2);
      g.rotateX(Math.PI / 2);
      g.translate(0, 0, 0.08);
      return prepRigidGeo(g, (_x, _y, _z, _u, _v, c) => c.setHex(0xf2b086), () => [0.82, 0.45]);
    })();
    const dactylGeo = (() => {
      const g = new THREE.ConeGeometry(0.009, 0.09, 6);
      g.rotateX(Math.PI / 2);
      g.translate(0, 0.010, 0.045);
      return prepRigidGeo(g, (_x, _y, _z, _u, _v, c) => c.setHex(0xfff0e2), () => [0.90, 0.45]);
    })();

    const crabMat = makeSkinnedUnderwaterMat({
      key: 'sur_spidercrab_3d', map: crabTex, roughness: 0.46, metalness: 0.05, envMapIntensity: 0.45,
      rimCol: [0.85, 0.44, 0.24], rimStrength: 0.18,
    });

    const legConfigs = []; // 8 walking legs: 4 left (+X), 4 right (-X)
    const hipAngles = [0.58, 0.22, -0.18, -0.58];
    const hipZOff = [0.08, 0.02, -0.04, -0.10];
    for (let side = 0; side < 2; side++) {
      const sgn = side === 0 ? 1 : -1;
      for (let p = 0; p < 4; p++) {
        legConfigs.push({
          side: sgn, pairIdx: p, tripod: (side + p) % 2,
          hx: sgn * 0.11, hy: 0.01, hz: hipZOff[p],
          restFootX: sgn * (0.82 - p * 0.04),
          restFootZ: hipZOff[p] + Math.sin(hipAngles[p]) * 0.72,
        });
      }
    }

    const N = 7;
    const caraIM = new THREE.InstancedMesh(caraGeo, crabMat, N);
    const clawArmIM = new THREE.InstancedMesh(clawArmGeo, crabMat, N * 2);
    const clawForeIM = new THREE.InstancedMesh(clawForeGeo, crabMat, N * 2);
    const palmIM = new THREE.InstancedMesh(palmGeo, crabMat, N * 2);
    const dactylIM = new THREE.InstancedMesh(dactylGeo, crabMat, N * 2);
    const merusIM = new THREE.InstancedMesh(merusGeo, crabMat, N * 8);
    const lowerLegIM = new THREE.InstancedMesh(lowerLegGeo, crabMat, N * 8);
    const allIM = [caraIM, clawArmIM, clawForeIM, palmIM, dactylIM, merusIM, lowerLegIM];
    allIM.forEach(im => { im.frustumCulled = false; });
    scene.add(...allIM);

    const crabs = [];
    const rPos = new THREE.Vector3(), rNrm = new THREE.Vector3();
    function pickWay(origin, prevPos, rMin, rMax) {
      const cPos = new THREE.Vector3(), cNrm = new THREE.Vector3();
      for (let t = 0; t < 36; t++) {
        const a = R(0, 6.283), r = R(rMin, rMax);
        const wx = origin.x + Math.cos(a) * r, wz = origin.z + Math.sin(a) * r;
        surfaceAt(wx, wz, cPos, cNrm);
        if (cNrm.y < 0.50 || Math.abs(cPos.y - prevPos.y) > 0.70) continue;
        return cPos.clone();
      }
      return null;
    }

    for (let i = 0; i < N; i++) {
      if (i < 3) sampleRockSurface(-1.8, -1.5, 4.5, 0.06, 0.56, rayHeight, surfaceAt, slopeRocks, rPos, rNrm);
      else if (i < 5) sampleRockSurface(3.2, 2.2, 4.8, 0.05, 0.55, rayHeight, surfaceAt, slopeRocks, rPos, rNrm);
      else sampleRockSurface(10.5, -2.5, 5.2, 0.04, 0.58, rayHeight, surfaceAt, slopeRocks, rPos, rNrm);

      const w0 = rPos.clone();
      const w1 = pickWay(w0, w0, 0.8, 2.1) || w0.clone();
      const w2 = pickWay(w0, w1, 0.8, 2.1) || w1.clone();
      const seg01 = w0.distanceTo(w1), seg12 = w1.distanceTo(w2), seg20 = w2.distanceTo(w0);
      const totalLen = seg01 + seg12 + seg20;

      const root = new THREE.Group();
      const scale = i === 0 ? 1.48 : R(1.12, 1.56);
      root.scale.setScalar(scale);
      const bodyGrp = new THREE.Object3D();
      root.add(bodyGrp);

      const claws = [-1, 1].map(sgn => {
        const sh = new THREE.Object3D(); sh.position.set(sgn * 0.095, 0.005, 0.13);
        const elb = new THREE.Object3D(); elb.position.set(0, 0, 0.36);
        const wr = new THREE.Object3D(); wr.position.set(0, 0, 0.30);
        const pin = new THREE.Object3D(); pin.position.set(0, 0.010, 0.08);
        wr.add(pin); elb.add(wr); sh.add(elb); bodyGrp.add(sh);
        return { sgn, sh, elb, wr, pin };
      });

      const legs = legConfigs.map(cfg => {
        const hipPivot = new THREE.Object3D(); hipPivot.position.set(cfg.hx, cfg.hy, cfg.hz);
        const kneePivot = new THREE.Object3D(); kneePivot.position.set(0, 0, L1);
        hipPivot.add(kneePivot); root.add(hipPivot);
        const initFx = w0.x + cfg.restFootX * scale, initFz = w0.z + cfg.restFootZ * scale;
        const initFoot = new THREE.Vector3(initFx, rayHeight(initFx, initFz), initFz);
        return {
          ...cfg, hipPivot, kneePivot,
          plantedWorld: initFoot.clone(), stepStart: initFoot.clone(), stepTarget: initFoot.clone(),
          stepping: false, stepProg: 0,
        };
      });

      const initA = R(0, 6.283);
      crabs.push({
        root, bodyGrp, claws, legs, scale,
        wps: [w0, w1, w2], segLens: [seg01, seg12, seg20], totalLen,
        pathS: R(0, Math.max(totalLen, 0.01)), walkSpeed: R(0.14, 0.22),
        walkDur: R(5.2, 8.0), pauseDur: R(3.8, 6.5), cycOff: rand(),
        diagBias: R(-0.18, 0.18), walkBlend: totalLen > 0.2 ? 1 : 0,
        clawPhase: R(0, 6.28), smoothNrm: rNrm.clone(),
        headDir: new THREE.Vector3(Math.sin(initA), 0, Math.cos(initA)),
        livePos: w0.clone(),
      });
    }

    const up = new THREE.Vector3(0, 1, 0), iq = new THREE.Quaternion(), yawQ = new THREE.Quaternion(), worldUpQ = new THREE.Quaternion();
    const invMat = new THREE.Matrix4(), idealWorld = new THREE.Vector3(), localFoot = new THREE.Vector3();
    const zFwd = new THREE.Vector3(0, 0, 1), qHip = new THREE.Quaternion(), qKnee = new THREE.Quaternion(), mvDir = new THREE.Vector3();
    let prevT = -1;

    function update(t) {
      const dt = prevT < 0 ? 0.016 : Math.min(Math.max(t - prevT, 0), 0.1);
      prevT = t;
      crabs.forEach((cr, ci) => {
        const cycDur = cr.walkDur + cr.pauseDur;
        const uCyc = (t / cycDur + cr.cycOff) % 1.0;
        const isWalking = cr.totalLen > 0.2 && uCyc < (cr.walkDur / cycDur);
        cr.walkBlend += ((isWalking ? 1.0 : 0.0) - cr.walkBlend) * (1 - Math.exp(-dt * 4.5));
        cr.clawPhase += dt * (isWalking ? 1.1 : 2.1);

        if (cr.totalLen > 0.2) {
          cr.pathS = (cr.pathS + dt * cr.walkSpeed * cr.walkBlend) % cr.totalLen;
          let s = cr.pathS, idxSeg = 0;
          if (s >= cr.segLens[0]) {
            s -= cr.segLens[0]; idxSeg = 1;
            if (s >= cr.segLens[1]) { s -= cr.segLens[1]; idxSeg = 2; }
          }
          const a = cr.wps[idxSeg], b = cr.wps[(idxSeg + 1) % 3];
          const f = clamp(s / Math.max(cr.segLens[idxSeg], 0.001), 0, 1);
          surfaceAt(lerp(a.x, b.x, f), lerp(a.z, b.z, f), rPos, rNrm);
          cr.smoothNrm.lerp(rNrm, 1 - Math.exp(-dt * 5.0)).normalize();
          cr.root.position.copy(rPos).addScaledVector(cr.smoothNrm, 0.34 * cr.scale);

          mvDir.set(b.x - a.x, 0, b.z - a.z);
          if (mvDir.lengthSq() > 1e-6) {
            mvDir.normalize();
            const diagAng = cr.diagBias + (isWalking ? 0 : Math.sin(cr.clawPhase * 0.4) * 0.14);
            const ca = Math.cos(diagAng), sa = Math.sin(diagAng);
            cr.headDir.x += (mvDir.x * ca - mvDir.z * sa - cr.headDir.x) * (1 - Math.exp(-dt * 2.5));
            cr.headDir.z += (mvDir.x * sa + mvDir.z * ca - cr.headDir.z) * (1 - Math.exp(-dt * 2.5));
            cr.headDir.normalize();
          }
        } else {
          surfaceAt(cr.wps[0].x, cr.wps[0].z, rPos, rNrm);
          cr.smoothNrm.lerp(rNrm, 1 - Math.exp(-dt * 4.0)).normalize();
          cr.root.position.copy(rPos).addScaledVector(cr.smoothNrm, 0.34 * cr.scale);
        }

        iq.setFromUnitVectors(up, cr.smoothNrm).slerp(worldUpQ, 0.45);
        yawQ.setFromAxisAngle(up, Math.atan2(cr.headDir.x, cr.headDir.z));
        cr.root.quaternion.copy(iq).multiply(yawQ);
        cr.bodyGrp.position.y = Math.sin(cr.clawPhase * 1.1) * 0.008;
        cr.root.updateMatrix();
        cr.root.matrixWorld.copy(cr.root.matrix);
        invMat.copy(cr.root.matrixWorld).invert();
        cr.livePos.copy(cr.root.position);

        const probeAmt = 0.25 + 0.75 * (1.0 - cr.walkBlend);
        cr.claws.forEach(cl => {
          const ph = cr.clawPhase + cl.sgn * 1.0;
          cl.sh.rotation.set(0.18 + Math.sin(ph) * 0.16 * probeAmt, -cl.sgn * (0.28 + Math.cos(ph * 0.7) * 0.14 * probeAmt), 0);
          cl.elb.rotation.set(0.32 + Math.cos(ph) * 0.12 * probeAmt, -cl.sgn * 0.35, 0);
          cl.wr.rotation.set(0.18 * probeAmt, -cl.sgn * 0.24, 0);
          cl.pin.rotation.x = -0.05 - Math.max(0, Math.sin(ph * 1.4)) * 0.36 * probeAmt;
        });

        const anyStepping = cr.legs.some(l => l.stepping);
        if (!anyStepping) {
          let maxStretch = 0, needTripod = -1;
          for (const l of cr.legs) {
            idealWorld.set(l.restFootX, -0.34, l.restFootZ).applyMatrix4(cr.root.matrixWorld);
            idealWorld.y = rayHeight(idealWorld.x, idealWorld.z);
            const dist = idealWorld.distanceTo(l.plantedWorld);
            if (dist > maxStretch) { maxStretch = dist; needTripod = l.tripod; }
          }
          if (maxStretch > 0.24 * cr.scale && needTripod >= 0) {
            for (const l of cr.legs) {
              if (l.tripod === needTripod) {
                l.stepping = true; l.stepProg = 0;
                l.stepStart.copy(l.plantedWorld);
                idealWorld.set(l.restFootX, -0.34, l.restFootZ).applyMatrix4(cr.root.matrixWorld);
                idealWorld.x += cr.headDir.x * cr.walkSpeed * cr.walkBlend * 0.42;
                idealWorld.z += cr.headDir.z * cr.walkSpeed * cr.walkBlend * 0.42;
                idealWorld.y = rayHeight(idealWorld.x, idealWorld.z);
                l.stepTarget.copy(idealWorld);
              }
            }
          }
        }

        for (const l of cr.legs) {
          if (l.stepping) {
            l.stepProg = Math.min(1, l.stepProg + dt * 2.8);
            const ease = s01(0, 1, l.stepProg);
            idealWorld.lerpVectors(l.stepStart, l.stepTarget, ease);
            idealWorld.y += Math.sin(ease * Math.PI) * 0.18 * cr.scale;
            if (l.stepProg >= 1) { l.stepping = false; l.plantedWorld.copy(l.stepTarget); }
          } else {
            idealWorld.copy(l.plantedWorld);
          }
          localFoot.copy(idealWorld).applyMatrix4(invMat);
          const { dir1, dir2 } = solveCrabLegIK(l.hx, l.hy, l.hz, localFoot.x, localFoot.y, localFoot.z, L1, L2);
          qHip.setFromUnitVectors(zFwd, dir1);
          l.hipPivot.quaternion.copy(qHip);
          qKnee.setFromUnitVectors(zFwd, dir2);
          l.kneePivot.quaternion.copy(qHip).invert().multiply(qKnee);
        }

        cr.root.updateMatrixWorld(true);
        caraIM.setMatrixAt(ci, cr.bodyGrp.matrixWorld);
        cr.claws.forEach((cl, ki) => {
          clawArmIM.setMatrixAt(ci * 2 + ki, cl.sh.matrixWorld);
          clawForeIM.setMatrixAt(ci * 2 + ki, cl.elb.matrixWorld);
          palmIM.setMatrixAt(ci * 2 + ki, cl.wr.matrixWorld);
          dactylIM.setMatrixAt(ci * 2 + ki, cl.pin.matrixWorld);
        });
        cr.legs.forEach((l, li) => {
          merusIM.setMatrixAt(ci * 8 + li, l.hipPivot.matrixWorld);
          lowerLegIM.setMatrixAt(ci * 8 + li, l.kneePivot.matrixWorld);
        });
      });
      allIM.forEach(im => { im.instanceMatrix.needsUpdate = true; });
    }
    update(0);
    return { update, getAnchorPos(out) { return out.copy(crabs[0].livePos); } };
  }

  // ================================================================ RIG 10 (Vol.04): 3D TRANSLUCENT BIOLUMINESCENT SAKURA SHRIMP SWARM (サクラエビ)
  function createRiggedSakuraShrimps(shrimpTex, _profile) {
    const pos = [], nrm = [], uvs = [], part = [], idx = [];
    const appendGeo = (raw, uvFn, partFn) => {
      const g = toNonIndexedClean(raw);
      const gp = g.attributes.position, gn = g.attributes.normal, n = gp.count;
      const base = pos.length / 3;
      for (let i = 0; i < n; i++) {
        const x = gp.getX(i), y = gp.getY(i), z = gp.getZ(i);
        const [u, v] = uvFn(x, y, z);
        const p4 = partFn(x, y, z);
        pos.push(x, y, z); nrm.push(gn.getX(i), gn.getY(i), gn.getZ(i)); uvs.push(u, v);
        part.push(p4[0], p4[1], p4[2], p4[3]);
        idx.push(base + i);
      }
    };

    // 1) Internal ruby-pink glowing hepatopancreas & photophore core (Part = 4) FIRST
    const core = new THREE.SphereGeometry(0.032, 10, 8);
    core.scale(0.85, 0.92, 2.2);
    core.translate(0, 0.01, 0.06);
    appendGeo(core, () => [0.64, 0.50], () => [4, 0, 0, 0]);

    // 2) Twin long sweeping crimson antennae (Part = 1 / 2)
    for (let s = 0; s < 2; s++) {
      const sgn = s === 0 ? 1 : -1;
      const aRings = [];
      for (let k = 0; k <= 10; k++) {
        const f = k / 10;
        const az = 0.22 - f * 0.62;
        const ay = 0.02 + Math.sin(f * Math.PI * 0.85) * 0.14;
        const ax = sgn * (0.014 + f * 0.065);
        aRings.push({ cx: ax, cy: ay, cz: az, rx: 0.0028 * (1 - f * 0.7), ry: 0.0028 * (1 - f * 0.7) });
      }
      appendGeo(buildLoftedTube(aRings, 5, false, true), (_x, _y, z) => [
        clamp(0.45 + z * 0.65, 0.14, 0.84), 0.76,
      ], (_x, _y, z) => [sgn > 0 ? 1 : 2, clamp((0.22 - z) / 0.62, 0, 1), sgn, 0]);
    }

    // 3) 5 pairs of rhythmic swimming pleopods (Part = 3)
    for (let p = 0; p < 5; p++) {
      const pz = 0.0 - p * 0.045;
      for (const sgn of [-1, 1]) {
        const pg = new THREE.PlaneGeometry(0.016, 0.065, 1, 2);
        pg.translate(sgn * 0.018, -0.042, pz);
        appendGeo(pg, () => [0.36 + (4 - p) * 0.04, 0.28], () => [3, p * 0.85, sgn, 0]);
      }
    }

    // 4) Tail uropod fan (Part = 0.5)
    const fan = new THREE.PlaneGeometry(0.11, 0.12, 3, 2);
    fan.rotateX(Math.PI / 2);
    fan.translate(0, -0.01, -0.32);
    appendGeo(fan, (x, _y, z) => [clamp(0.06 + (z + 0.38) * 0.85, 0.03, 0.18), clamp(0.42 + x * 1.4, 0.28, 0.56)], () => [0.5, 0, 0, 1]);

    // 5) Outer translucent glass carapace + 6 arched abdominal segments (Part = 0) LAST
    const bRings = [];
    for (let i = 0; i <= 16; i++) {
      const f = i / 16; // 0 tail(-0.27) -> 1 rostrum(+0.24)
      const z = lerp(-0.27, 0.24, f);
      const arch = Math.sin(f * Math.PI) * 0.028;
      const r = 0.044 * Math.sin(Math.pow(clamp(f, 0.04, 0.96), 0.65) * Math.PI);
      bRings.push({ cx: 0, cy: arch, cz: z, rx: Math.max(0.005, r * 0.82), ry: Math.max(0.005, r * 1.05) });
    }
    appendGeo(buildLoftedTube(bRings, 12, true, true), (_x, y, z) => [
      clamp(0.14 + (z + 0.27) / 0.51 * 0.78, 0.12, 0.94),
      clamp(0.46 + y * 1.6, 0.30, 0.64),
    ], (_x, _y, z) => [0, clamp((0.24 - z) / 0.51, 0, 1), 0, 0]);

    const geo = new THREE.BufferGeometry();
    geo.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3));
    geo.setAttribute('normal', new THREE.Float32BufferAttribute(nrm, 3));
    geo.setAttribute('uv', new THREE.Float32BufferAttribute(uvs, 2));
    geo.setAttribute('aPart', new THREE.Float32BufferAttribute(part, 4));
    geo.setIndex(idx);

    const N = 140;
    const instDataArr = new Float32Array(N * 4);
    const instDataAttr = new THREE.InstancedBufferAttribute(instDataArr, 4);
    geo.setAttribute('aInstData', instDataAttr);

    const mat = new THREE.ShaderMaterial({
      side: THREE.DoubleSide, fog: false, transparent: true, depthWrite: false,
      uniforms: { uTime: T, uMap: { value: shrimpTex }, uSun: { value: SUN_DIR }, uSurf: { value: SURF } },
      vertexShader: `attribute vec4 aPart; attribute vec4 aInstData;
        uniform float uTime;
        varying vec2 vUv; varying vec3 vN; varying vec3 vWorld; varying vec4 vPart; varying float vSeed;
        void main(){
          vUv = uv; vPart = aPart; vSeed = aInstData.y;
          vec3 p = position; vec3 nLocal = normal;
          float ph = aInstData.x;
          float amp = aInstData.z;
          // 尾扇の推進弾き + 腹部スナップ
          if (aPart.x < 0.75) {
            float tail01 = aPart.y;
            float flick = sin(ph - tail01 * 2.8) * 0.048 * tail01 * amp;
            p.y += flick;
            p.x += cos(ph * 0.7 + aInstData.y * 6.0) * 0.012 * tail01;
          } else if (aPart.x < 2.5) {
            // 紅触角の流麗な水流なびき
            float tip01 = aPart.y;
            p.x += sin(ph * 0.55 - tip01 * 3.5) * 0.052 * tip01;
            p.y += cos(ph * 0.48 - tip01 * 3.0) * 0.036 * tip01;
          } else if (aPart.x < 3.5) {
            // 遊泳肢プレオポッドのメタクロナル波
            float sw = sin(ph * 1.45 - aPart.y) * 0.032;
            p.z += sw * smoothstep(-0.01, -0.07, p.y);
          }
          vec4 wp = modelMatrix * instanceMatrix * vec4(p, 1.0);
          vWorld = wp.xyz;
          vN = normalize(mat3(modelMatrix) * mat3(instanceMatrix) * nLocal);
          gl_Position = projectionMatrix * viewMatrix * wp;
        }`,
      fragmentShader: `uniform sampler2D uMap; uniform vec3 uSun; uniform float uTime;
        varying vec2 vUv; varying vec3 vN; varying vec3 vWorld; varying vec4 vPart; varying float vSeed;
        ${ABSORB_GLSL}
        void main(){
          vec4 texel = texture2D(uMap, vUv);
          vec3 n = normalize(vN); if (!gl_FrontFacing) n = -n;
          vec3 V = normalize(cameraPosition - vWorld);
          float rim = pow(1.0 - clamp(dot(n, V), 0.0, 1.0), 2.1);
          vec3 lit; float alpha;
          if (vPart.x > 3.5) {
            // 体内桜色肝膵臓＆青白発光点
            float bio = 0.75 + 0.35 * sin(uTime * 3.2 + vSeed * 25.0);
            lit = vec3(1.05, 0.34, 0.52) * bio + vec3(0.28, 0.76, 1.05) * 0.32 * bio;
            alpha = 0.88;
          } else if (vPart.x > 0.75 && vPart.x < 2.5) {
            lit = vec3(0.96, 0.24, 0.34) * (0.72 + 0.35 * rim);
            alpha = 0.84;
          } else {
            lit = mix(texel.rgb, vec3(1.0, 0.56, 0.72), rim * 0.45) * 0.92;
            lit += vec3(0.32, 0.68, 1.0) * rim * 0.48;
            alpha = clamp(0.28 + rim * 0.52 + texel.a * 0.42, 0.20, 0.90);
          }
          lit = ${scatterFn}(lit, vWorld, cameraPosition, uSun);
          gl_FragColor = vec4(lit, alpha);
        }`
    });

    const mesh = new THREE.InstancedMesh(geo, mat, N);
    mesh.frustumCulled = false;
    scene.add(mesh);

    const shrimps = Array.from({ length: N }, (_, i) => {
      const isHero = i < 24;
      const rad = isHero ? R(1.2, 4.6) : R(3.5, 11.5);
      const ang = R(0, 6.283);
      return {
        cx: isHero ? -2.2 : -1.0,
        cz: isHero ? 2.5 : 1.0,
        rad, ang, speed: R(0.14, 0.28),
        baseY: isHero ? R(14.5, 18.5) : R(12.2, 20.4),
        yWaveAmp: R(0.45, 1.35), yFreq: R(0.18, 0.42),
        seed: rand(), ph: R(0, 6.28), scale: isHero ? R(0.48, 0.68) : R(0.38, 0.62),
        livePos: new THREE.Vector3(),
      };
    });

    const dm = new THREE.Object3D(), tmpP = new THREE.Vector3(), tmpN = new THREE.Vector3(), lookT = new THREE.Vector3();
    let prevT = -1;
    function update(t) {
      const dt = prevT < 0 ? 0.016 : Math.min(Math.max(t - prevT, 0), 0.1);
      prevT = t;
      shrimps.forEach((sh, i) => {
        const a0 = sh.ang + t * sh.speed * 0.24;
        const a1 = a0 + 0.06;
        const y0 = sh.baseY + Math.sin(t * sh.yFreq + sh.seed * 6.28) * sh.yWaveAmp;
        const y1 = sh.baseY + Math.sin((t + 0.15) * sh.yFreq + sh.seed * 6.28) * sh.yWaveAmp;
        tmpP.set(sh.cx + Math.cos(a0) * sh.rad, y0, sh.cz + Math.sin(a0) * sh.rad);
        tmpN.set(sh.cx + Math.cos(a1) * sh.rad, y1, sh.cz + Math.sin(a1) * sh.rad);
        sh.ph += dt * (7.2 + Math.sin(t * 0.8 + sh.seed * 12.0) * 2.2);

        dm.position.copy(tmpP);
        dm.lookAt(lookT.copy(tmpN));
        dm.scale.setScalar(sh.scale);
        dm.updateMatrix();
        mesh.setMatrixAt(i, dm.matrix);
        sh.livePos.copy(tmpP);

        instDataArr[i * 4] = sh.ph;
        instDataArr[i * 4 + 1] = sh.seed;
        instDataArr[i * 4 + 2] = 0.85 + 0.35 * Math.sin(t * 1.4 + sh.seed * 9.0);
        instDataArr[i * 4 + 3] = 0;
      });
      instDataAttr.needsUpdate = true;
      mesh.instanceMatrix.needsUpdate = true;
    }
    update(0);
    return { update, getAnchorPos(out) { return out.copy(shrimps[0].livePos); } };
  }

  // ================================================================ RIG 11 (Vol.04): 25-BONE SKINNED FLAPJACK OCTOPUS (メンダコ)
  function createRiggedFlapjackOctopuses(mendakoTex, _profile, rayHeight, surfaceAt, seepRocks) {
    // 25 Bones: B0 Dome Head, B1..B2 L-EarFin, B3..B4 R-EarFin, B5..B20 8 Arm+Web Skirt (2 bones each)
    const parts = [];
    const dome = new THREE.SphereGeometry(0.14, 18, 12);
    dome.scale(1.04, 0.78, 1.08);
    dome.translate(0, 0.085, 0);
    parts.push(prepSkinnedGeo(dome, () => [0, 1.0], null, (x, y, z) => [
      clamp(0.50 + z * 1.4, 0.32, 0.72), clamp(0.66 + y * 1.2 + x * 0.4, 0.46, 0.90),
    ]));
    for (const sgn of [-1, 1]) {
      const eye = new THREE.SphereGeometry(0.025, 10, 8);
      eye.translate(sgn * 0.072, 0.098, 0.092);
      parts.push(prepSkinnedGeo(eye, () => [0, 1.0], (_x, _y, _z, _u, _v, c) => c.setHex(0x0c0b0e), () => [0.58, 0.72]));
    }
    // Paired Ear-Like Lateral Fins (B1..2 Left, B3..4 Right)
    for (let s = 0; s < 2; s++) {
      const sgn = s === 0 ? 1 : -1;
      const b0 = s === 0 ? 1 : 3;
      const fg = new THREE.BoxGeometry(0.12, 0.016, 0.075, 6, 1, 3);
      const fp = fg.attributes.position;
      for (let i = 0; i < fp.count; i++) {
        const lx = fp.getX(i), y0 = fp.getY(i), z0 = fp.getZ(i);
        const f = sgn > 0 ? clamp((lx + 0.06) / 0.12, 0, 1) : clamp((0.06 - lx) / 0.12, 0, 1);
        const chord = Math.sin(clamp(0.18 + f * 0.80, 0, 1) * Math.PI);
        fp.setXYZ(i, sgn * (0.105 + f * 0.12), 0.125 + y0 * (1 - f * 0.4), -0.02 + z0 * chord);
      }
      fg.computeVertexNormals();
      parts.push(prepSkinnedGeo(fg, x => {
        const f = clamp((Math.abs(x) - 0.105) / 0.12, 0, 1);
        const w = s01(0.25, 0.85, f);
        return [b0, 1 - w, b0 + 1, w];
      }, null, (x, _y, z) => [clamp(0.40 + z * 1.4, 0.28, 0.56), clamp(0.76 + Math.abs(x) * 0.4, 0.72, 0.90)]));
    }

    // Continuous 8-Arm Umbrella Skirt (B5..B20)
    const nRad = 32, nRing = 10;
    const skPos = [], skUv = [], skIdx = [];
    for (let ir = 0; ir <= nRing; ir++) {
      const fr = ir / nRing;
      for (let ia = 0; ia <= nRad; ia++) {
        const th = (ia / nRad) * Math.PI * 2;
        const lobe = 0.036 * Math.max(0, Math.cos(th * 4.0)) * Math.pow(fr, 1.5);
        const rad = lerp(0.10, 0.30, fr) + lobe;
        const y = lerp(0.055, -0.032, Math.pow(fr, 0.85)) + Math.sin(fr * Math.PI) * 0.014;
        skPos.push(Math.sin(th) * rad, y, Math.cos(th) * rad);
        skUv.push(clamp(0.50 + Math.cos(th) * fr * 0.42, 0.06, 0.94), clamp(0.32 - fr * 0.20, 0.08, 0.55));
      }
    }
    const st = nRad + 1;
    for (let ir = 0; ir < nRing; ir++) {
      for (let ia = 0; ia < nRad; ia++) {
        const a = ir * st + ia, b = a + 1, c = a + st, d = c + 1;
        skIdx.push(a, c, b, b, c, d);
      }
    }
    const skGeo = new THREE.BufferGeometry();
    skGeo.setAttribute('position', new THREE.Float32BufferAttribute(skPos, 3));
    skGeo.setAttribute('uv', new THREE.Float32BufferAttribute(skUv, 2));
    skGeo.setIndex(skIdx);
    skGeo.computeVertexNormals();
    parts.push(prepSkinnedGeo(skGeo, (x, _y, z) => {
      const r = Math.hypot(x, z);
      const fr = clamp((r - 0.10) / 0.22, 0, 1);
      if (fr < 0.08) return [0, 1.0];
      let ang = Math.atan2(x, z); if (ang < 0) ang += Math.PI * 2;
      const armF = (ang / (Math.PI * 2)) * 8.0;
      const a0 = Math.floor(armF) % 8, a1 = (a0 + 1) % 8;
      const blendA = armF - Math.floor(armF);
      const b0 = 5 + a0 * 2 + (fr > 0.52 ? 1 : 0);
      const b1 = 5 + a1 * 2 + (fr > 0.52 ? 1 : 0);
      return [b0, 1 - blendA, b1, blendA];
    }));

    const menGeo = mergeGeometries(parts);
    const menMat = makeSkinnedUnderwaterMat({
      key: 'sur_mendako_skinned', map: mendakoTex, roughness: 0.32, metalness: 0.02, envMapIntensity: 0.46,
      side: THREE.DoubleSide, rimCol: [1.0, 0.56, 0.40], rimStrength: 0.30,
    });

    function buildMenRig() {
      const bones = [];
      const b0 = new THREE.Bone(); bones.push(b0); // 0 Dome
      const b1 = new THREE.Bone(); b1.position.set(0.105, 0.125, -0.02); b0.add(b1); bones.push(b1);
      const b2 = new THREE.Bone(); b2.position.set(0.06, 0, 0); b1.add(b2); bones.push(b2);
      const b3 = new THREE.Bone(); b3.position.set(-0.105, 0.125, -0.02); b0.add(b3); bones.push(b3);
      const b4 = new THREE.Bone(); b4.position.set(-0.06, 0, 0); b3.add(b4); bones.push(b4);
      for (let a = 0; a < 8; a++) {
        const th = (a / 8) * Math.PI * 2;
        const ba = new THREE.Bone(); ba.position.set(Math.sin(th) * 0.11, 0.03, Math.cos(th) * 0.11);
        b0.add(ba); bones.push(ba);
        const bt = new THREE.Bone(); bt.position.set(Math.sin(th) * 0.10, -0.03, Math.cos(th) * 0.10);
        ba.add(bt); bones.push(bt);
      }
      const mesh = new THREE.SkinnedMesh(menGeo, menMat);
      mesh.frustumCulled = false; mesh.add(b0); mesh.updateMatrixWorld(true);
      mesh.bind(new THREE.Skeleton(bones));
      scene.add(mesh);
      return { mesh, bones };
    }

    const rPos = new THREE.Vector3(), rNrm = new THREE.Vector3();
    const mendakos = Array.from({ length: 5 }, (_, i) => {
      sampleRockSurface(12.4 + R(-2.8, 2.8), -1.8 + R(-3.2, 3.2), 3.6, 0.02, 0.62, rayHeight, surfaceAt, seepRocks, rPos, rNrm);
      const pA = rPos.clone();
      sampleRockSurface(12.4 + R(-2.8, 2.8), -1.8 + R(-3.2, 3.2), 3.6, 0.02, 0.62, rayHeight, surfaceAt, seepRocks, rPos, rNrm);
      const pB = rPos.clone();
      return {
        pA, pB, yawA: R(0, 6.28), yawB: R(0, 6.28),
        scale: i === 0 ? 1.32 : R(0.95, 1.35),
        cycLen: R(14.0, 20.0), cycOff: i === 0 ? 0.56 : rand(),
        livePos: pA.clone(), rig: buildMenRig(),
      };
    });

    function update(t) {
      mendakos.forEach((md, i) => {
        const u = (t / md.cycLen + md.cycOff) % 1.0;
        let px, py, pz, ry, bellPulse = 0, earAmp = 0.25;
        if (u < 0.42 || (u >= 0.54 && u < 0.92)) {
          const isA = u < 0.42;
          const p = isA ? md.pA : md.pB;
          px = p.x; py = p.y + 0.04 * md.scale; pz = p.z;
          ry = (isA ? md.yawA : md.yawB) + Math.sin(t * 0.35 + i) * 0.18;
          earAmp = 0.28;
        } else {
          const isGo = u < 0.54;
          const pS = isGo ? md.pA : md.pB, pE = isGo ? md.pB : md.pA;
          const h = (u - (isGo ? 0.42 : 0.92)) / (isGo ? 0.12 : 0.08);
          const ease = s01(0, 1, h);
          px = lerp(pS.x, pE.x, ease);
          pz = lerp(pS.z, pE.z, ease);
          py = lerp(pS.y, pE.y, ease) + 0.04 * md.scale + Math.sin(ease * Math.PI) * 1.15;
          ry = Math.atan2(pE.x - pS.x, pE.z - pS.z);
          bellPulse = Math.sin(h * Math.PI * 5.0);
          earAmp = 0.72;
        }
        const { mesh, bones } = md.rig;
        mesh.position.set(px, py, pz);
        mesh.rotation.set(bellPulse * 0.06, ry, 0);
        mesh.scale.setScalar(md.scale);
        md.livePos.copy(mesh.position);

        const earFlap = Math.sin(t * 4.2 + i * 1.7) * earAmp;
        bones[1].rotation.z = earFlap; bones[2].rotation.z = earFlap * 0.55;
        bones[3].rotation.z = -earFlap; bones[4].rotation.z = -earFlap * 0.55;

        for (let a = 0; a < 8; a++) {
          const th = (a / 8) * Math.PI * 2;
          const curl = bellPulse * 0.32 + Math.sin(t * 1.6 + a * 0.5 + i) * 0.05;
          bones[5 + a * 2].rotation.set(Math.cos(th) * curl, 0, -Math.sin(th) * curl);
          bones[6 + a * 2].rotation.set(Math.cos(th) * curl * 0.7, 0, -Math.sin(th) * curl * 0.7);
        }
      });
    }
    update(0);
    return { update, getAnchorPos(out) { return out.copy(mendakos[0].livePos); } };
  }

  // ================================================================ RIG 12 (Vol.04): INSTANCED 3D GIANT ISOPOD (オオグソクムシ)
  function createRiggedGiantIsopods(isoTex, _profile, rayHeight, surfaceAt, seepRocks) {
    // 1. Head shield + 7 articulated tergite plates + scalloped pleotelson + 2 antennae + 14 metachronal legs
    const mkPlate = (zLen, wScale, u0, u1) => {
      const g = new THREE.CylinderGeometry(0.11 * wScale, 0.11 * wScale, zLen, 12, 1, false, -Math.PI * 0.5, Math.PI);
      g.rotateZ(Math.PI / 2);
      g.rotateY(Math.PI / 2);
      g.scale(1.0, 0.45, 1.0);
      return prepRigidGeo(g, null, (x, _y, z) => [
        clamp(lerp(u0, u1, (z + zLen * 0.5) / zLen), 0.04, 0.80),
        clamp(0.50 + x * 2.2, 0.22, 0.78),
      ]);
    };
    const headGeo = mkPlate(0.075, 0.88, 0.66, 0.78);
    const tergiteGeo = mkPlate(0.058, 1.0, 0.32, 0.65);
    const telsonGeo = mkPlate(0.11, 0.94, 0.05, 0.28);
    const antGeo = (() => {
      const g = new THREE.CylinderGeometry(0.0018, 0.0038, 0.16, 5);
      g.rotateX(Math.PI / 2); g.translate(0, 0, 0.08);
      return prepRigidGeo(g, (_x, _y, _z, _u, _v, c) => c.setHex(0xd6cfc8), () => [0.82, 0.62]);
    })();
    const legGeo = (() => {
      const g = new THREE.CylinderGeometry(0.004, 0.007, 0.078, 5);
      g.rotateZ(Math.PI * 0.38); g.translate(0.024, -0.018, 0);
      return prepRigidGeo(g, (_x, _y, _z, _u, _v, c) => c.setHex(0xd8cfc2), () => [0.46, 0.24]);
    })();

    const isoMat = makeSkinnedUnderwaterMat({
      key: 'sur_isopod_3d', map: isoTex, roughness: 0.42, metalness: 0.05, envMapIntensity: 0.44,
      rimCol: [0.64, 0.78, 0.95], rimStrength: 0.20,
    });

    const N = 10;
    const headIM = new THREE.InstancedMesh(headGeo, isoMat, N);
    const tergiteIM = new THREE.InstancedMesh(tergiteGeo, isoMat, N * 7);
    const telsonIM = new THREE.InstancedMesh(telsonGeo, isoMat, N);
    const antIM = new THREE.InstancedMesh(antGeo, isoMat, N * 2);
    const legIM = new THREE.InstancedMesh(legGeo, isoMat, N * 14);
    const allIM = [headIM, tergiteIM, telsonIM, antIM, legIM];
    allIM.forEach(im => { im.frustumCulled = false; });
    scene.add(...allIM);

    const rPos = new THREE.Vector3(), rNrm = new THREE.Vector3();
    const isopods = Array.from({ length: N }, (_, i) => {
      sampleRockSurface(12.2 + R(-3.6, 3.6), -1.8 + R(-4.2, 4.2), 4.5, 0.01, 0.62, rayHeight, surfaceAt, seepRocks, rPos, rNrm);
      return {
        cx: rPos.x, cz: rPos.z, rad: R(0.65, 1.55),
        ang: R(0, 6.283), speed: R(0.16, 0.28),
        scale: i === 0 ? 1.45 : R(1.05, 1.45),
        phase: rand() * 6.28, livePos: rPos.clone(),
        ants: [new THREE.Object3D(), new THREE.Object3D()],
        tergites: Array.from({ length: 7 }, () => new THREE.Object3D()),
        legs: Array.from({ length: 14 }, () => new THREE.Object3D()),
        head: new THREE.Object3D(), telson: new THREE.Object3D(),
        root: new THREE.Group(),
      };
    });
    isopods.forEach(iso => {
      iso.root.scale.setScalar(iso.scale);
      iso.root.add(iso.head, iso.telson, ...iso.ants, ...iso.tergites, ...iso.legs);
    });

    const up = new THREE.Vector3(0, 1, 0), iq = new THREE.Quaternion(), yq = new THREE.Quaternion(), dm = new THREE.Vector3();
    function update(t) {
      isopods.forEach((iso, idx) => {
        const cyc = (t * 0.08 + iso.phase * 0.1) % 1.0;
        const moving = cyc < 0.72;
        const moveScale = moving ? 1.0 : 0.08;
        const a0 = iso.ang + t * iso.speed * 0.35;
        const px = iso.cx + Math.cos(a0) * iso.rad;
        const pz = iso.cz + Math.sin(a0) * iso.rad;
        const nx = iso.cx + Math.cos(a0 + 0.08) * iso.rad;
        const nz = iso.cz + Math.sin(a0 + 0.08) * iso.rad;
        surfaceAt(px, pz, rPos, rNrm);
        iso.root.position.copy(rPos).addScaledVector(rNrm, 0.036 * iso.scale);
        dm.set(nx - px, 0, nz - pz).normalize();
        iq.setFromUnitVectors(up, rNrm);
        yq.setFromAxisAngle(up, Math.atan2(dm.x, dm.z));
        iso.root.quaternion.copy(iq).multiply(yq);
        iso.livePos.copy(iso.root.position);

        const bodyFlex = Math.sin(t * 2.2 + iso.phase) * 0.06;
        iso.head.position.set(0, 0.004, 0.21);
        iso.head.rotation.set(0.08, bodyFlex * 0.6, 0);
        iso.ants.forEach((an, ai) => {
          const sgn = ai === 0 ? -1 : 1;
          an.position.set(sgn * 0.032, 0.014, 0.23);
          an.rotation.set(0.08 + Math.sin(t * 3.8 + iso.phase + ai) * 0.14, sgn * (0.35 + Math.cos(t * 2.8 + iso.phase + ai) * 0.22), 0);
        });
        iso.tergites.forEach((tg, ti) => {
          tg.position.set(Math.sin(bodyFlex * ti * 0.3) * 0.008, 0.008 - Math.abs(ti - 3) * 0.001, 0.14 - ti * 0.050);
          tg.rotation.set(0, bodyFlex * (ti - 3) * 0.22, 0);
        });
        iso.telson.position.set(0, 0.002, -0.22);
        iso.telson.rotation.set(-0.08, -bodyFlex * 0.5, 0);

        for (let p = 0; p < 7; p++) {
          for (let s = 0; s < 2; s++) {
            const sgn = s === 0 ? 1 : -1;
            const li = p * 2 + s;
            const lg = iso.legs[li];
            const mPh = t * 7.5 * moveScale + iso.phase - p * 0.68 + s * Math.PI * 0.5;
            lg.position.set(sgn * 0.085, 0.002, 0.14 - p * 0.050);
            lg.rotation.set(Math.sin(mPh) * 0.34 * moveScale, sgn < 0 ? Math.PI : 0, Math.max(0, Math.cos(mPh)) * 0.22 * moveScale);
          }
        }

        iso.root.updateMatrixWorld(true);
        headIM.setMatrixAt(idx, iso.head.matrixWorld);
        telsonIM.setMatrixAt(idx, iso.telson.matrixWorld);
        iso.ants.forEach((an, ai) => antIM.setMatrixAt(idx * 2 + ai, an.matrixWorld));
        iso.tergites.forEach((tg, ti) => tergiteIM.setMatrixAt(idx * 7 + ti, tg.matrixWorld));
        iso.legs.forEach((lg, li) => legIM.setMatrixAt(idx * 14 + li, lg.matrixWorld));
      });
      allIM.forEach(im => { im.instanceMatrix.needsUpdate = true; });
    }
    update(0);
    return { update, getAnchorPos(out) { return out.copy(isopods[0].livePos); } };
  }

  // ================================================================ RIG 13 (Vol.05): 11-BONE SKINNED BOTTLENOSE DOLPHIN (ミナミバンドウイルカ)
  function createRiggedBottlenoseDolphins(dolphinTex, _profile) {
    // 11 Bones: B0 Thorax Core, B1..B4 Tail Spine+Peduncle, B5 Head/Rostrum, B6 Dorsal Fin, B7 L-Flipper, B8 R-Flipper, B9..B10 Flukes
    const parts = [];
    const bRings = [];
    for (let i = 0; i <= 24; i++) {
      const f = i / 24; // 0 tail(-0.52) -> 1 rostrum(+0.54)
      const z = lerp(-0.52, 0.54, f);
      let r = 0.01;
      if (f < 0.78) {
        r = 0.115 * Math.sin(Math.pow(clamp(f / 0.80, 0.02, 0.99), 0.72) * Math.PI * 0.96);
      } else if (f < 0.89) {
        // melon forehead
        r = lerp(0.088, 0.044, s01(0.78, 0.89, f));
      } else {
        // slender beak rostrum
        r = lerp(0.032, 0.012, s01(0.89, 1.0, f));
      }
      bRings.push({ cx: 0, cy: f > 0.89 ? -0.014 : 0, cz: z, rx: Math.max(0.008, r * 0.92), ry: Math.max(0.008, r * 1.04) });
    }
    const skinBody = (_x, _y, z) => {
      if (z >= 0.24) { const w = s01(0.24, 0.34, z); return [0, 1 - w, 5, w]; }
      if (z >= 0.02) return [0, 1.0];
      const f = clamp((0.02 - z) / 0.54, 0, 1) * 3.0;
      const k = Math.min(2, Math.floor(f)), w = s01(0, 1, f - k);
      return [1 + k, 1 - w, 2 + k, w];
    };
    parts.push(prepSkinnedGeo(buildLoftedTube(bRings, 16, true, true), skinBody, null, (_x, y, z) => [
      clamp((z + 0.52) / 1.06 * 0.92 + 0.04, 0.04, 0.96),
      clamp(0.46 + y * 2.2, 0.28, 0.66),
    ]));

    // Falcate Dorsal Fin (B6)
    const dFin = new THREE.BoxGeometry(0.014, 0.16, 0.14, 1, 5, 4);
    const dfp = dFin.attributes.position;
    for (let i = 0; i < dfp.count; i++) {
      const x0 = dfp.getX(i), y0 = dfp.getY(i), z0 = dfp.getZ(i);
      const fy = (y0 + 0.08) / 0.16;
      dfp.setXYZ(i, x0 * (1 - fy * 0.6), 0.095 + fy * 0.16, 0.02 + z0 * (1 - fy * 0.55) - fy * 0.07);
    }
    dFin.computeVertexNormals();
    parts.push(prepSkinnedGeo(dFin, () => [6, 1.0], null, (_x, y, z) => [clamp(0.46 + z * 0.6, 0.38, 0.54), clamp(0.68 + y * 0.85, 0.68, 0.92)]));

    // Paired Pectoral Flippers (B7 L, B8 R)
    for (let s = 0; s < 2; s++) {
      const sgn = s === 0 ? 1 : -1;
      const fg = new THREE.BoxGeometry(0.20, 0.014, 0.085, 6, 1, 3);
      const fp = fg.attributes.position;
      for (let i = 0; i < fp.count; i++) {
        const lx = fp.getX(i), y0 = fp.getY(i), z0 = fp.getZ(i);
        const f = sgn > 0 ? clamp((lx + 0.10) / 0.20, 0, 1) : clamp((0.10 - lx) / 0.20, 0, 1);
        fp.setXYZ(i, sgn * (0.075 + f * 0.19), -0.04 - f * 0.06 + y0 * (1 - f * 0.4), 0.20 + z0 * (1 - f * 0.55) - f * 0.09);
      }
      fg.computeVertexNormals();
      parts.push(prepSkinnedGeo(fg, () => [s === 0 ? 7 : 8, 1.0], null, () => [0.64, 0.24]));
    }

    // Horizontal Tail Flukes (B9 L, B10 R)
    for (let s = 0; s < 2; s++) {
      const sgn = s === 0 ? 1 : -1;
      const tg = new THREE.BoxGeometry(0.18, 0.012, 0.10, 6, 1, 3);
      const tp = tg.attributes.position;
      for (let i = 0; i < tp.count; i++) {
        const lx = tp.getX(i), y0 = tp.getY(i), z0 = tp.getZ(i);
        const f = sgn > 0 ? clamp((lx + 0.09) / 0.18, 0, 1) : clamp((0.09 - lx) / 0.18, 0, 1);
        tp.setXYZ(i, sgn * (0.015 + f * 0.18), y0 * (1 - f * 0.5), -0.50 + z0 * (1 - f * 0.5) - f * 0.07);
      }
      tg.computeVertexNormals();
      parts.push(prepSkinnedGeo(tg, () => [s === 0 ? 9 : 10, 1.0], null, () => [0.08, 0.45]));
    }

    const dolGeo = mergeGeometries(parts);
    const dolMat = makeSkinnedUnderwaterMat({
      key: 'oga_dolphin_skinned', map: dolphinTex, roughness: 0.22, metalness: 0.06, envMapIntensity: 0.72,
      rimCol: [0.42, 0.78, 1.0], rimStrength: 0.28,
    });

    function buildDolphinRig() {
      const bones = [];
      const b0 = new THREE.Bone(); bones.push(b0); // 0 Thorax
      for (let k = 1; k <= 4; k++) {
        const b = new THREE.Bone(); b.position.set(0, 0, k === 1 ? 0.02 : -0.14);
        (k === 1 ? b0 : bones[bones.length - 1]).add(b); bones.push(b);
      } // 1..4 Tail Spine
      const b5 = new THREE.Bone(); b5.position.set(0, 0, 0.26); b0.add(b5); bones.push(b5);
      const b6 = new THREE.Bone(); b6.position.set(0, 0.095, 0.0); b0.add(b6); bones.push(b6);
      const b7 = new THREE.Bone(); b7.position.set(0.075, -0.04, 0.18); b0.add(b7); bones.push(b7);
      const b8 = new THREE.Bone(); b8.position.set(-0.075, -0.04, 0.18); b0.add(b8); bones.push(b8);
      const b9 = new THREE.Bone(); b9.position.set(0.015, 0, -0.10); bones[4].add(b9); bones.push(b9);
      const b10 = new THREE.Bone(); b10.position.set(-0.015, 0, -0.10); bones[4].add(b10); bones.push(b10);
      const mesh = new THREE.SkinnedMesh(dolGeo, dolMat);
      mesh.frustumCulled = false; mesh.add(b0); mesh.updateMatrixWorld(true);
      mesh.bind(new THREE.Skeleton(bones));
      scene.add(mesh);
      return { mesh, bones };
    }

    const dolphins = Array.from({ length: 4 }, (_, i) => ({
      off: new THREE.Vector3((i - 1.5) * 1.4, (i % 2 === 0 ? 0.5 : -0.4), -i * 1.1),
      scale: R(2.1, 2.55), phase: i * 1.3, rollPhase: R(0, 6.28),
      dir: new THREE.Vector3(0, 0, 1), livePos: new THREE.Vector3(), rig: buildDolphinRig(),
    }));
    const path = (t, o) => o.set(8.5 + Math.sin(t * 0.085) * 8.5, 16.5 + Math.sin(t * 0.16) * 2.6, -2.0 + Math.cos(t * 0.075) * 11.5);
    const p0 = new THREE.Vector3(), p1 = new THREE.Vector3(), dV = new THREE.Vector3(), lookT = new THREE.Vector3();

    function update(t) {
      dolphins.forEach((dl, i) => {
        path(t, p0).add(dl.off); path(t + 0.14, p1).add(dl.off);
        dV.subVectors(p1, p0);
        if (dV.lengthSq() > 1e-8) dl.dir.lerp(dV.normalize(), 0.10).normalize();
        const { mesh, bones } = dl.rig;
        mesh.position.copy(p0);
        mesh.lookAt(lookT.copy(p0).add(dl.dir));
        mesh.rotateZ(Math.sin(t * 0.35 + dl.rollPhase) * 0.28);
        mesh.scale.setScalar(dl.scale);
        dl.livePos.copy(p0);

        const ph = t * 6.8 + dl.phase;
        bones[1].rotation.x = Math.sin(ph) * 0.12;
        bones[2].rotation.x = Math.sin(ph - 0.6) * 0.18;
        bones[3].rotation.x = Math.sin(ph - 1.2) * 0.24;
        bones[4].rotation.x = Math.sin(ph - 1.8) * 0.30;
        bones[5].rotation.set(Math.sin(ph + 0.4) * 0.08, Math.sin(t * 0.7 + i) * 0.14, 0);
        bones[7].rotation.z = Math.sin(ph * 0.5) * 0.08;
        bones[8].rotation.z = -Math.sin(ph * 0.5) * 0.08;
      });
    }
    update(0);
    return { update, getAnchorPos(out) { return out.copy(dolphins[0].livePos); } };
  }

  // ================================================================ RIG 14 (Vol.05): 12-BONE SKINNED HUMPBACK WHALE (ザトウクジラ親子)
  function createRiggedHumpbackWhales(whaleTex, _profile) {
    // 12 Bones: B0 Thorax, B1..B4 Tail Spine, B5 Head, B6..B8 L-Long Flipper, B9..B11 R-Long Flipper
    const parts = [];
    const wRings = [];
    for (let i = 0; i <= 26; i++) {
      const f = i / 26; // 0 tail(-0.56) -> 1 rostrum(+0.52)
      const z = lerp(-0.56, 0.52, f);
      const r = 0.145 * Math.sin(Math.pow(clamp(f, 0.02, 0.99), 0.68) * Math.PI * 0.96);
      wRings.push({ cx: 0, cy: 0, cz: z, rx: Math.max(0.01, r * 0.96), ry: Math.max(0.01, r * 1.12) });
    }
    const skinWhale = (_x, _y, z) => {
      if (z >= 0.22) { const w = s01(0.22, 0.32, z); return [0, 1 - w, 5, w]; }
      if (z >= 0.0) return [0, 1.0];
      const f = clamp(-z / 0.56, 0, 1) * 3.0;
      const k = Math.min(2, Math.floor(f)), w = s01(0, 1, f - k);
      return [1 + k, 1 - w, 2 + k, w];
    };
    parts.push(prepSkinnedGeo(buildLoftedTube(wRings, 18, true, true), skinWhale, null, (_x, y, z) => [
      clamp((z + 0.56) / 1.08 * 0.92 + 0.04, 0.04, 0.96),
      clamp(0.54 + y * 1.8, 0.34, 0.78),
    ]));

    // Iconic Long Scalloped Pectoral Flippers (3 bones each, white ventral underside)
    const whiteUnder = new THREE.Color(0xedf4fa);
    for (let s = 0; s < 2; s++) {
      const sgn = s === 0 ? 1 : -1;
      const b0 = s === 0 ? 6 : 9;
      const fg = new THREE.BoxGeometry(0.46, 0.018, 0.095, 12, 1, 3);
      const fp = fg.attributes.position;
      for (let i = 0; i < fp.count; i++) {
        const lx = fp.getX(i), y0 = fp.getY(i), z0 = fp.getZ(i);
        const f = sgn > 0 ? clamp((lx + 0.23) / 0.46, 0, 1) : clamp((0.23 - lx) / 0.46, 0, 1);
        const chord = Math.sin(clamp(0.18 + f * 0.80, 0, 1) * Math.PI);
        fp.setXYZ(i, sgn * (0.11 + f * 0.45), -0.055 - f * 0.12 + y0 * (1 - f * 0.45), 0.16 + z0 * chord - f * 0.18);
      }
      fg.computeVertexNormals();
      parts.push(prepSkinnedGeo(fg, x => {
        const f = clamp((Math.abs(x) - 0.11) / 0.45, 0, 1) * 2.0;
        const k = Math.min(1, Math.floor(f)), w = s01(0, 1, f - k);
        return [b0 + k, 1 - w, b0 + k + 1, w];
      }, (_x, y, _z, _u, _v, c) => (y < -0.10 ? c.copy(whiteUnder) : c.setHex(0xffffff)), () => [0.56, 0.25]));
    }

    // Broad Notched Tail Flukes (B4)
    const flukes = new THREE.BoxGeometry(0.42, 0.016, 0.13, 10, 1, 3);
    const flp = flukes.attributes.position;
    for (let i = 0; i < flp.count; i++) {
      const x0 = flp.getX(i), y0 = flp.getY(i), z0 = flp.getZ(i);
      const ax = Math.abs(x0) / 0.21;
      flp.setXYZ(i, x0, y0 * (1 - ax * 0.5), -0.54 + z0 * (1 - ax * 0.45) - ax * 0.06);
    }
    flukes.computeVertexNormals();
    parts.push(prepSkinnedGeo(flukes, () => [4, 1.0], null, () => [0.09, 0.48]));

    const whaleGeo = mergeGeometries(parts);
    const whaleMat = makeSkinnedUnderwaterMat({
      key: 'oga_whale_skinned', map: whaleTex, roughness: 0.34, metalness: 0.04, envMapIntensity: 0.58,
      rimCol: [0.38, 0.72, 1.0], rimStrength: 0.24,
    });

    function buildWhaleRig() {
      const bones = [];
      const b0 = new THREE.Bone(); bones.push(b0);
      for (let k = 1; k <= 4; k++) {
        const b = new THREE.Bone(); b.position.set(0, 0, k === 1 ? 0.0 : -0.14);
        (k === 1 ? b0 : bones[bones.length - 1]).add(b); bones.push(b);
      }
      const b5 = new THREE.Bone(); b5.position.set(0, 0, 0.24); b0.add(b5); bones.push(b5);
      for (const sgn of [1, -1]) {
        const bs = new THREE.Bone(); bs.position.set(sgn * 0.11, -0.055, 0.16); b0.add(bs); bones.push(bs);
        const bm = new THREE.Bone(); bm.position.set(sgn * 0.15, -0.04, -0.06); bs.add(bm); bones.push(bm);
        const bt = new THREE.Bone(); bt.position.set(sgn * 0.15, -0.04, -0.06); bm.add(bt); bones.push(bt);
      }
      const mesh = new THREE.SkinnedMesh(whaleGeo, whaleMat);
      mesh.frustumCulled = false; mesh.add(b0); mesh.updateMatrixWorld(true);
      mesh.bind(new THREE.Skeleton(bones));
      scene.add(mesh);
      return { mesh, bones };
    }

    const whales = [
      { off: new THREE.Vector3(0, 0, 0), scale: 7.8, phase: 0.0, dir: new THREE.Vector3(0, 0, 1), livePos: new THREE.Vector3(), rig: buildWhaleRig() },
      { off: new THREE.Vector3(2.8, -1.6, -2.4), scale: 4.1, phase: 1.2, dir: new THREE.Vector3(0, 0, 1), livePos: new THREE.Vector3(), rig: buildWhaleRig() },
    ];
    const path = (t, o) => o.set(22.0 + Math.sin(t * 0.028) * 7.5, 13.5 + Math.sin(t * 0.055) * 2.5, -4.0 + Math.cos(t * 0.024) * 16.0);
    const p0 = new THREE.Vector3(), p1 = new THREE.Vector3(), dV = new THREE.Vector3(), lookT = new THREE.Vector3();

    function update(t) {
      whales.forEach((wh, i) => {
        path(t, p0).add(wh.off); path(t + 0.25, p1).add(wh.off);
        dV.subVectors(p1, p0);
        if (dV.lengthSq() > 1e-8) wh.dir.lerp(dV.normalize(), 0.05).normalize();
        const { mesh, bones } = wh.rig;
        mesh.position.copy(p0);
        mesh.lookAt(lookT.copy(p0).add(wh.dir));
        mesh.scale.setScalar(wh.scale);
        wh.livePos.copy(p0);

        const ph = t * 1.45 + wh.phase;
        for (let k = 1; k <= 4; k++) bones[k].rotation.x = Math.sin(ph - k * 0.55) * (0.06 + k * 0.032);
        const flap = Math.sin(ph * 0.5) * 0.14;
        bones[6].rotation.z = flap; bones[7].rotation.z = flap * 0.6; bones[8].rotation.z = flap * 0.4;
        bones[9].rotation.z = -flap; bones[10].rotation.z = -flap * 0.6; bones[11].rotation.z = -flap * 0.4;
      });
    }
    update(0);
    return { update, getAnchorPos(out) { return out.copy(whales[0].livePos); } };
  }

  // ================================================================ RIG 15 (Vol.05): 19-BONE SKINNED BLOTCHED FANTAIL RAY (マダラエイ)
  function createRiggedFantailRays(rayTex, _profile, rayHeight, _surfaceAt) {
    // 19 Bones: B0 Center, B1..B4 L-Wing Rim, B5..B8 R-Wing Rim, B9..B12 Tail, B13..B18 Inner Disc
    const parts = [];
    const dg = new THREE.CylinderGeometry(0.46, 0.46, 0.048, 28, 1);
    const dp = dg.attributes.position;
    for (let i = 0; i < dp.count; i++) {
      let x = dp.getX(i), y = dp.getY(i), z = dp.getZ(i);
      const r = Math.hypot(x, z) / 0.46;
      const dome = Math.sqrt(Math.max(0.05, 1.0 - r * r * 0.88));
      z *= 1.08;
      y = y > 0 ? y * dome * 1.4 : y * 0.45;
      dp.setXYZ(i, x, y, z);
    }
    dg.computeVertexNormals();
    const whiteBelly = new THREE.Color(0xf2efe8);
    parts.push(prepSkinnedGeo(dg, x => {
      const ax = Math.abs(x);
      if (ax < 0.12) return [0, 1.0];
      const base = x > 0 ? 1 : 5;
      const seg = clamp((ax - 0.12) / 0.34, 0, 1) * 3.0;
      const k = Math.min(2, Math.floor(seg)), w = s01(0, 1, seg - k);
      return [base + k, 1 - w, base + k + 1, w];
    }, (_x, y, _z, _u, _v, c) => (y < -0.002 ? c.copy(whiteBelly) : c.setHex(0xffffff)), (x, _y, z) => [
      clamp(0.68 + z * 0.62, 0.42, 0.96), clamp(0.50 + (x / 0.92) * 0.92, 0.04, 0.96),
    ]));

    // Thick whip-tail (B9..B12)
    const tRings = [];
    for (let i = 0; i <= 12; i++) {
      const f = i / 12;
      const r = lerp(0.036, 0.006, Math.pow(f, 0.72));
      tRings.push({ cx: 0, cy: 0, cz: lerp(-0.36, -1.02, f), rx: r, ry: r });
    }
    parts.push(prepSkinnedGeo(buildLoftedTube(tRings, 8, false, true), (_x, _y, z) => {
      const f = clamp((-0.36 - z) / 0.66, 0, 1) * 3.0;
      const k = Math.min(2, Math.floor(f)), w = s01(0, 1, f - k);
      return [9 + k, 1 - w, 10 + k, w];
    }, (_x, _y, _z, _u, _v, c) => c.setHex(0x282624), () => [0.22, 0.50]));

    const rayGeo = mergeGeometries(parts);
    const rayMat = makeSkinnedUnderwaterMat({
      key: 'oga_fantail_ray_skinned', map: rayTex, roughness: 0.36, metalness: 0.04, envMapIntensity: 0.54,
      rimCol: [0.46, 0.78, 1.0], rimStrength: 0.22,
    });

    function buildFantailRig() {
      const bones = [];
      const b0 = new THREE.Bone(); bones.push(b0);
      for (const sgn of [1, -1]) {
        let p = b0;
        for (let k = 0; k < 4; k++) {
          const b = new THREE.Bone(); b.position.set(k === 0 ? sgn * 0.12 : sgn * 0.085, 0, 0);
          p.add(b); bones.push(b); p = b;
        }
      }
      let tp = b0;
      for (let k = 0; k < 4; k++) {
        const b = new THREE.Bone(); b.position.set(0, 0, k === 0 ? -0.36 : -0.165);
        tp.add(b); bones.push(b); tp = b;
      }
      const mesh = new THREE.SkinnedMesh(rayGeo, rayMat);
      mesh.frustumCulled = false; mesh.add(b0); mesh.updateMatrixWorld(true);
      mesh.bind(new THREE.Skeleton(bones));
      scene.add(mesh);
      return { mesh, bones };
    }

    const rays = Array.from({ length: 3 }, (_, i) => ({
      off: new THREE.Vector3((i - 1) * 2.2, 0, (i - 1) * 1.8),
      scale: R(1.75, 2.2), phase: i * 1.8, dir: new THREE.Vector3(1, 0, 0),
      livePos: new THREE.Vector3(), rig: buildFantailRig(),
    }));
    const path = (t, o) => o.set(-5.5 + Math.sin(t * 0.045) * 6.5, 4.5, 3.0 + Math.cos(t * 0.04) * 7.0);
    const p0 = new THREE.Vector3(), p1 = new THREE.Vector3(), dV = new THREE.Vector3(), lookT = new THREE.Vector3();

    function update(t) {
      rays.forEach(r => {
        path(t, p0).add(r.off); path(t + 0.2, p1).add(r.off);
        const h0 = rayHeight(p0.x, p0.z) + 0.55;
        const h1 = rayHeight(p1.x, p1.z) + 0.55;
        p0.y = h0 + Math.sin(t * 0.35 + r.phase) * 0.35;
        p1.y = h1 + Math.sin((t + 0.2) * 0.35 + r.phase) * 0.35;
        dV.subVectors(p1, p0);
        if (dV.lengthSq() > 1e-8) r.dir.lerp(dV.normalize(), 0.07).normalize();
        const { mesh, bones } = r.rig;
        mesh.position.copy(p0);
        mesh.lookAt(lookT.copy(p0).add(r.dir));
        mesh.scale.setScalar(r.scale);
        r.livePos.copy(p0);

        const ph = t * 3.2 + r.phase;
        for (let k = 0; k < 4; k++) {
          const wv = Math.sin(ph - k * 0.78) * (0.14 + k * 0.045);
          bones[1 + k].rotation.z = wv;
          bones[5 + k].rotation.z = -wv;
          bones[9 + k].rotation.y = Math.sin(ph * 0.5 - k * 0.6) * 0.08;
        }
      });
    }
    update(0);
    return { update, getAnchorPos(out) { return out.copy(rays[0].livePos); } };
  }

  // ================================================================ RIG 16 (Vol.06): 3D SEAHORSE (タツノオトシゴ)
  function createRiggedSeahorses(seahorseTex, profile, grassAnchors) {
    const pos = [], nrm = [], uvs = [], part = [], idx = [];
    const appendGeo = (raw, uvFn, partFn) => {
      const g = toNonIndexedClean(raw);
      const gp = g.attributes.position, gn = g.attributes.normal, n = gp.count;
      const base = pos.length / 3;
      for (let i = 0; i < n; i++) {
        const x = gp.getX(i), y = gp.getY(i), z = gp.getZ(i);
        const [u, v] = uvFn(x, y, z);
        const p4 = partFn(x, y, z);
        pos.push(x, y, z); nrm.push(gn.getX(i), gn.getY(i), gn.getZ(i)); uvs.push(u, v);
        part.push(p4[0], p4[1], p4[2], p4[3]);
        idx.push(base + i);
      }
    };

    // Upright S-curved armored trunk + horse head + coiled tail (Part = 0 body, Part = 1 dorsal fin, Part = 2 tail tip)
    const sRings = [];
    for (let i = 0; i <= 22; i++) {
      const f = i / 22; // 0 bottom curled tail -> 1 crown head
      const y = lerp(-0.46, 0.42, f);
      const zCurve = Math.sin(f * Math.PI * 1.45) * 0.07 + (f > 0.78 ? (f - 0.78) * 0.36 : 0);
      let r = 0.04;
      if (f < 0.25) r = lerp(0.008, 0.032, f / 0.25);
      else if (f < 0.68) r = 0.068 * Math.sin(((f - 0.20) / 0.55) * Math.PI) + 0.025;
      else if (f < 0.80) r = 0.038;
      else r = lerp(0.056, 0.014, (f - 0.80) / 0.20);
      sRings.push({ cx: 0, cy: y, cz: zCurve, rx: Math.max(0.006, r * 0.72), ry: Math.max(0.006, r) });
    }
    appendGeo(buildLoftedTube(sRings, 12, true, true), (_x, y, z) => [
      clamp(0.45 + z * 1.4, 0.22, 0.82), clamp((y + 0.46) / 0.90 * 0.90 + 0.05, 0.04, 0.96),
    ], (_x, y) => [y < -0.22 ? 2 : 0, clamp((-0.22 - y) / 0.24, 0, 1), 0, 0]);

    // Delicate fluttering dorsal fin on lower back (Part = 1)
    const dFin = new THREE.PlaneGeometry(0.08, 0.16, 3, 5);
    dFin.rotateY(Math.PI / 2);
    dFin.translate(0, -0.04, -0.09);
    appendGeo(dFin, (_x, y, z) => [clamp(0.32 + z * 0.8, 0.24, 0.42), clamp(0.42 + y * 1.2, 0.36, 0.56)], () => [1, 1, 0, 0]);

    const geo = new THREE.BufferGeometry();
    geo.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3));
    geo.setAttribute('normal', new THREE.Float32BufferAttribute(nrm, 3));
    geo.setAttribute('uv', new THREE.Float32BufferAttribute(uvs, 2));
    geo.setAttribute('aPart', new THREE.Float32BufferAttribute(part, 4));
    geo.setIndex(idx);

    const N = 18;
    const instDataArr = new Float32Array(N * 4);
    const instDataAttr = new THREE.InstancedBufferAttribute(instDataArr, 4);
    geo.setAttribute('aInstData', instDataAttr);

    const mat = new THREE.ShaderMaterial({
      side: THREE.DoubleSide, fog: false,
      uniforms: { uTime: T, uMap: { value: seahorseTex }, uSun: { value: SUN_DIR }, uSurf: { value: SURF } },
      vertexShader: `attribute vec4 aPart; attribute vec4 aInstData;
        uniform float uTime;
        varying vec2 vUv; varying vec3 vN; varying vec3 vWorld; varying vec4 vPart;
        void main(){
          vUv = uv; vPart = aPart;
          vec3 p = position;
          float ph = aInstData.x;
          if (aPart.x > 0.5 && aPart.x < 1.5) {
            // 高周波背鰭フラッター
            p.x += sin(ph * 18.0 + p.y * 30.0) * 0.022;
          } else if (aPart.x > 1.5) {
            // 尾先のしなやかな巻き戻し
            p.z += sin(ph * 1.8) * 0.025 * aPart.y;
          }
          vec4 wp = modelMatrix * instanceMatrix * vec4(p, 1.0);
          vWorld = wp.xyz;
          vN = normalize(mat3(modelMatrix) * mat3(instanceMatrix) * normal);
          gl_Position = projectionMatrix * viewMatrix * wp;
        }`,
      fragmentShader: `uniform sampler2D uMap; uniform vec3 uSun;
        varying vec2 vUv; varying vec3 vN; varying vec3 vWorld; varying vec4 vPart;
        ${ABSORB_GLSL}
        void main(){
          vec4 texel = texture2D(uMap, vUv);
          if (texel.a < 0.14) discard;
          vec3 n = normalize(vN); if (!gl_FrontFacing) n = -n;
          float diff = 0.52 + 0.48 * clamp(dot(n, uSun), 0.0, 1.0);
          vec3 lit = texel.rgb * diff;
          lit = ${scatterFn}(lit, vWorld, cameraPosition, uSun);
          gl_FragColor = vec4(lit, 1.0);
        }`
    });

    const mesh = new THREE.InstancedMesh(geo, mat, N);
    mesh.frustumCulled = false;
    scene.add(mesh);

    const horses = Array.from({ length: N }, (_, i) => {
      const anc = grassAnchors[i % grassAnchors.length];
      return {
        bx: anc.x + R(-0.4, 0.4), by: anc.y + R(0.45, 0.95), bz: anc.z + R(-0.4, 0.4),
        ph: R(0, 6.28), yaw: R(0, 6.28), scale: R(0.48, 0.72), livePos: anc.clone(),
      };
    });
    const dm = new THREE.Object3D();
    function update(t) {
      horses.forEach((h, i) => {
        const px = h.bx + Math.sin(t * 0.35 + h.ph) * 0.22;
        const py = h.by + Math.sin(t * 0.55 + h.ph * 1.4) * 0.14;
        const pz = h.bz + Math.cos(t * 0.30 + h.ph) * 0.22;
        dm.position.set(px, py, pz);
        dm.rotation.set(Math.sin(t * 0.6 + h.ph) * 0.12, h.yaw + Math.sin(t * 0.25 + h.ph) * 0.6, Math.cos(t * 0.5 + h.ph) * 0.08);
        dm.scale.setScalar(h.scale);
        dm.updateMatrix();
        mesh.setMatrixAt(i, dm.matrix);
        h.livePos.copy(dm.position);
        instDataArr[i * 4] = t + h.ph;
      });
      instDataAttr.needsUpdate = true;
      mesh.instanceMatrix.needsUpdate = true;
    }
    update(0);
    return { update, getAnchorPos(out) { return out.copy(horses[0].livePos); } };
  }

  // ================================================================ RIG 17 (Vol.06): 10-BONE SKINNED FINLESS PORPOISE (スナメリ)
  function createRiggedFinlessPorpoises(porpoiseTex, _profile) {
    // 10 Bones: B0 Body, B1..B4 Tail Spine, B5 Rounded Melon Head (NO beak, NO dorsal fin!), B6..B7 Flippers, B8..B9 Flukes
    const parts = [];
    const pRings = [];
    for (let i = 0; i <= 22; i++) {
      const f = i / 22;
      const z = lerp(-0.50, 0.50, f);
      const r = f < 0.85
        ? 0.118 * Math.sin(Math.pow(clamp(f / 0.86, 0.03, 0.99), 0.72) * Math.PI * 0.96)
        : 0.095 * Math.cos(((f - 0.85) / 0.15) * Math.PI * 0.44);
      pRings.push({ cx: 0, cy: 0, cz: z, rx: Math.max(0.01, r * 0.94), ry: Math.max(0.01, r) });
    }
    const skinPorp = (_x, _y, z) => {
      if (z >= 0.22) { const w = s01(0.22, 0.32, z); return [0, 1 - w, 5, w]; }
      if (z >= 0.0) return [0, 1.0];
      const f = clamp(-z / 0.50, 0, 1) * 3.0;
      const k = Math.min(2, Math.floor(f)), w = s01(0, 1, f - k);
      return [1 + k, 1 - w, 2 + k, w];
    };
    parts.push(prepSkinnedGeo(buildLoftedTube(pRings, 16, true, true), skinPorp, null, (_x, y, z) => [
      clamp((z + 0.50) * 0.90 + 0.05, 0.05, 0.95), clamp(0.48 + y * 2.2, 0.30, 0.68),
    ]));
    for (let s = 0; s < 2; s++) {
      const sgn = s === 0 ? 1 : -1;
      const fg = new THREE.BoxGeometry(0.16, 0.014, 0.08, 5, 1, 2);
      const fp = fg.attributes.position;
      for (let i = 0; i < fp.count; i++) {
        const lx = fp.getX(i), y0 = fp.getY(i), z0 = fp.getZ(i);
        const f = sgn > 0 ? clamp((lx + 0.08) / 0.16, 0, 1) : clamp((0.08 - lx) / 0.16, 0, 1);
        fp.setXYZ(i, sgn * (0.075 + f * 0.15), -0.04 - f * 0.05 + y0 * (1 - f * 0.4), 0.18 + z0 * (1 - f * 0.5) - f * 0.06);
      }
      fg.computeVertexNormals();
      parts.push(prepSkinnedGeo(fg, () => [s === 0 ? 6 : 7, 1.0], null, () => [0.64, 0.24]));
    }
    for (let s = 0; s < 2; s++) {
      const sgn = s === 0 ? 1 : -1;
      const tg = new THREE.BoxGeometry(0.16, 0.012, 0.09, 5, 1, 2);
      const tp = tg.attributes.position;
      for (let i = 0; i < tp.count; i++) {
        const lx = tp.getX(i), y0 = tp.getY(i), z0 = tp.getZ(i);
        const f = sgn > 0 ? clamp((lx + 0.08) / 0.16, 0, 1) : clamp((0.08 - lx) / 0.16, 0, 1);
        tp.setXYZ(i, sgn * (0.012 + f * 0.16), y0 * (1 - f * 0.5), -0.48 + z0 * (1 - f * 0.5) - f * 0.05);
      }
      tg.computeVertexNormals();
      parts.push(prepSkinnedGeo(tg, () => [s === 0 ? 8 : 9, 1.0], null, () => [0.08, 0.46]));
    }

    const porpGeo = mergeGeometries(parts);
    const porpMat = makeSkinnedUnderwaterMat({
      key: 'seto_porpoise_skinned', map: porpoiseTex, roughness: 0.24, metalness: 0.05, envMapIntensity: 0.68,
      rimCol: [0.56, 0.94, 0.88], rimStrength: 0.26,
    });

    function buildPorpRig() {
      const bones = [];
      const b0 = new THREE.Bone(); bones.push(b0);
      for (let k = 1; k <= 4; k++) {
        const b = new THREE.Bone(); b.position.set(0, 0, k === 1 ? 0.0 : -0.125);
        (k === 1 ? b0 : bones[bones.length - 1]).add(b); bones.push(b);
      }
      const b5 = new THREE.Bone(); b5.position.set(0, 0, 0.24); b0.add(b5); bones.push(b5);
      const b6 = new THREE.Bone(); b6.position.set(0.075, -0.04, 0.16); b0.add(b6); bones.push(b6);
      const b7 = new THREE.Bone(); b7.position.set(-0.075, -0.04, 0.16); b0.add(b7); bones.push(b7);
      const b8 = new THREE.Bone(); b8.position.set(0.012, 0, -0.10); bones[4].add(b8); bones.push(b8);
      const b9 = new THREE.Bone(); b9.position.set(-0.012, 0, -0.10); bones[4].add(b9); bones.push(b9);
      const mesh = new THREE.SkinnedMesh(porpGeo, porpMat);
      mesh.frustumCulled = false; mesh.add(b0); mesh.updateMatrixWorld(true);
      mesh.bind(new THREE.Skeleton(bones));
      scene.add(mesh);
      return { mesh, bones };
    }

    const porpoises = Array.from({ length: 4 }, (_, i) => ({
      off: new THREE.Vector3((i - 1.5) * 1.3, (i % 2 === 0 ? 0.35 : -0.25), -i * 0.9),
      scale: R(1.55, 1.90), phase: i * 1.4, dir: new THREE.Vector3(1, 0, 0), livePos: new THREE.Vector3(), rig: buildPorpRig(),
    }));
    const path = (t, o) => o.set(Math.sin(t * 0.08) * 10.5, 8.8 + Math.sin(t * 0.16) * 2.2, Math.cos(t * 0.068) * 9.5);
    const p0 = new THREE.Vector3(), p1 = new THREE.Vector3(), dV = new THREE.Vector3(), lookT = new THREE.Vector3();

    function update(t) {
      porpoises.forEach((pp, i) => {
        path(t, p0).add(pp.off); path(t + 0.16, p1).add(pp.off);
        dV.subVectors(p1, p0);
        if (dV.lengthSq() > 1e-8) pp.dir.lerp(dV.normalize(), 0.09).normalize();
        const { mesh, bones } = pp.rig;
        mesh.position.copy(p0);
        mesh.lookAt(lookT.copy(p0).add(pp.dir));
        mesh.scale.setScalar(pp.scale);
        pp.livePos.copy(p0);

        const ph = t * 6.4 + pp.phase;
        for (let k = 1; k <= 4; k++) bones[k].rotation.x = Math.sin(ph - k * 0.55) * (0.09 + k * 0.045);
        bones[5].rotation.set(Math.sin(ph + 0.5) * 0.09, Math.sin(t * 1.1 + i) * 0.18, 0);
      });
    }
    update(0);
    return { update, getAnchorPos(out) { return out.copy(porpoises[0].livePos); } };
  }

  // ================================================================ RIG 18 (Vol.06): INSTANCED 3D HORSESHOE CRAB (カブトガニ)
  function createRiggedHorseshoeCrabs(crabTex, _profile, rayHeight, surfaceAt) {
    // 4 InstancedMeshes: prosomaIM, opisthosomaIM, telsonIM, legIM (N*10)
    const prosomaGeo = (() => {
      const g = new THREE.SphereGeometry(0.22, 16, 10, 0, Math.PI * 2, 0, Math.PI * 0.52);
      g.scale(1.06, 0.36, 0.96);
      return prepRigidGeo(g, null, (x, _y, z) => [clamp(0.72 + z * 0.85, 0.55, 0.94), clamp(0.50 + x * 1.8, 0.16, 0.84)]);
    })();
    const opisGeo = (() => {
      const g = new THREE.CylinderGeometry(0.14, 0.11, 0.18, 6);
      g.rotateX(Math.PI / 2); g.scale(1.0, 0.32, 1.0); g.translate(0, 0.03, -0.09);
      return prepRigidGeo(g, null, (x, _y, z) => [clamp(0.52 + z * 0.85, 0.38, 0.58), clamp(0.50 + x * 1.8, 0.24, 0.76)]);
    })();
    const telsonGeo = (() => {
      const g = new THREE.ConeGeometry(0.016, 0.36, 6);
      g.rotateX(-Math.PI / 2); g.translate(0, 0.02, -0.18);
      return prepRigidGeo(g, (_x, _y, _z, _u, _v, c) => c.setHex(0x6e5d38), () => [0.22, 0.50]);
    })();
    const legGeo = (() => {
      const g = new THREE.CylinderGeometry(0.005, 0.008, 0.09, 5);
      g.rotateZ(Math.PI * 0.34); g.translate(0.03, -0.02, 0);
      return prepRigidGeo(g, (_x, _y, _z, _u, _v, c) => c.setHex(0x88744a), () => [0.68, 0.50]);
    })();

    const hMat = makeSkinnedUnderwaterMat({
      key: 'seto_horseshoe_3d', map: crabTex, roughness: 0.44, metalness: 0.06, envMapIntensity: 0.48,
      rimCol: [0.56, 0.86, 0.72], rimStrength: 0.18,
    });

    const N = 7;
    const prosomaIM = new THREE.InstancedMesh(prosomaGeo, hMat, N);
    const opisIM = new THREE.InstancedMesh(opisGeo, hMat, N);
    const telsonIM = new THREE.InstancedMesh(telsonGeo, hMat, N);
    const legIM = new THREE.InstancedMesh(legGeo, hMat, N * 10);
    [prosomaIM, opisIM, telsonIM, legIM].forEach(im => { im.frustumCulled = false; });
    scene.add(prosomaIM, opisIM, telsonIM, legIM);

    const crabs = Array.from({ length: N }, (_, i) => ({
      cx: 9.5 + R(-3.5, 3.5), cz: 3.5 + R(-3.5, 3.5), rad: R(0.9, 2.2),
      ang: R(0, 6.283), speed: R(0.12, 0.22), scale: R(0.95, 1.35), phase: rand() * 6.28,
      livePos: new THREE.Vector3(),
      root: new THREE.Group(), opis: new THREE.Object3D(), telson: new THREE.Object3D(),
      legs: Array.from({ length: 10 }, () => new THREE.Object3D()),
    }));
    crabs.forEach(c => {
      c.root.scale.setScalar(c.scale);
      c.opis.position.set(0, 0.01, -0.14);
      c.telson.position.set(0, 0.01, -0.17);
      c.opis.add(c.telson);
      c.root.add(c.opis, ...c.legs);
    });

    const rPos = new THREE.Vector3(), rNrm = new THREE.Vector3(), up = new THREE.Vector3(0, 1, 0);
    const iq = new THREE.Quaternion(), yq = new THREE.Quaternion(), dm = new THREE.Vector3();
    function update(t) {
      crabs.forEach((cr, idx) => {
        const a = cr.ang + t * cr.speed * 0.35;
        const px = cr.cx + Math.cos(a) * cr.rad, pz = cr.cz + Math.sin(a) * cr.rad;
        const nx = cr.cx + Math.cos(a + 0.08) * cr.rad, nz = cr.cz + Math.sin(a + 0.08) * cr.rad;
        surfaceAt(px, pz, rPos, rNrm);
        cr.root.position.copy(rPos).addScaledVector(rNrm, 0.018 * cr.scale);
        dm.set(nx - px, 0, nz - pz).normalize();
        iq.setFromUnitVectors(up, rNrm);
        yq.setFromAxisAngle(up, Math.atan2(dm.x, dm.z));
        cr.root.quaternion.copy(iq).multiply(yq);
        cr.livePos.copy(cr.root.position);

        cr.opis.rotation.x = Math.sin(t * 1.4 + cr.phase) * 0.06;
        cr.telson.rotation.set(Math.sin(t * 1.2 + cr.phase) * 0.08, Math.cos(t * 0.9 + cr.phase) * 0.14, 0);
        for (let p = 0; p < 5; p++) {
          for (let s = 0; s < 2; s++) {
            const sgn = s === 0 ? 1 : -1;
            const lg = cr.legs[p * 2 + s];
            const mph = t * 5.6 + cr.phase - p * 0.6 + s * 1.5;
            lg.position.set(sgn * 0.08, 0.015, 0.08 - p * 0.042);
            lg.rotation.set(Math.sin(mph) * 0.30, sgn < 0 ? Math.PI : 0, Math.cos(mph) * 0.18);
          }
        }
        cr.root.updateMatrixWorld(true);
        prosomaIM.setMatrixAt(idx, cr.root.matrixWorld);
        opisIM.setMatrixAt(idx, cr.opis.matrixWorld);
        telsonIM.setMatrixAt(idx, cr.telson.matrixWorld);
        cr.legs.forEach((lg, li) => legIM.setMatrixAt(idx * 10 + li, lg.matrixWorld));
      });
      [prosomaIM, opisIM, telsonIM, legIM].forEach(im => { im.instanceMatrix.needsUpdate = true; });
    }
    update(0);
    return { update, getAnchorPos(out) { return out.copy(crabs[0].livePos); } };
  }

  // ================================================================ RIG 19 (Vol.06): 61-BONE SKINNED COMMON OCTOPUS (マダコ)
  function createRiggedCommonOctopuses(octoTex, profile, rayHeight, surfaceAt, straitRocks) {
    return createRiggedGiantOctopuses(octoTex, profile, rayHeight, surfaceAt, straitRocks);
  }

  return {
    RiggedSchool,
    createRiggedHanasakiCrabs,
    createRiggedGiantOctopuses,
    createRiggedSpottedSeals,
    createRiggedCliones,
    createRiggedSeaTurtles,
    createRiggedEagleRays,
    createRiggedSquids,
    createRiggedSpiderCrabs,
    createRiggedSakuraShrimps,
    createRiggedFlapjackOctopuses,
    createRiggedGiantIsopods,
    createRiggedBottlenoseDolphins,
    createRiggedHumpbackWhales,
    createRiggedFantailRays,
    createRiggedSeahorses,
    createRiggedFinlessPorpoises,
    createRiggedHorseshoeCrabs,
    createRiggedCommonOctopuses,
  };
}
