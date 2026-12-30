(() => {
  const ASSET_BASE = window.location.origin + "/assets";
  const TERRARIUM_URL = `${ASSET_BASE}/map/terrarium/{z}/{x}/{y}.png`;
  const RESORT_URL = `${ASSET_BASE}/gudauri/resort.geojson`;

  let terrainMode = "SATELLITE"; // SATELLITE | ALPINE_TOPO | SLOPE_ANGLE | ASPECT | SUN_SHADE
  let sunHour = 11.0;
  let sunMonth = 2; // Feb winter sun
  let lightTheme = false;
  let satelliteEnabled = true;
  let is3DMode = true;
  let routePlannerActive = false;
  let meetingPickerActive = false;
  let plannedWaypoints = [];
  let replayPoints = [];
  let replayIndex = 0;
  let replayProgress = 0.0;
  let replayPlaying = false;
  let replaySpeed = 4;
  let replay3DMode = false;
  let replaySmoothBearing = 0;
  let replayPitchCurrent = 0;
  let replayZoomCurrent = 14.2;
  let replayRafId = null;
  let replayLastFrameTime = 0;
  let lastNotifiedIndex = -1;

  const terrariumCache = new Map();

  function decodeTerrariumPixel(r, g, b) {
    return r * 256 + g + b / 256 - 32768;
  }

  async function loadTerrariumImageData(z, x, y) {
    const key = `${z}/${x}/${y}`;
    if (terrariumCache.has(key)) return terrariumCache.get(key);
    const url = `${ASSET_BASE}/map/terrarium/${z}/${x}/${y}.png`;
    try {
      const resp = await fetch(url);
      if (!resp.ok) return null;
      const blob = await resp.blob();
      const bmp = await createImageBitmap(blob);
      const c = document.createElement("canvas");
      c.width = bmp.width;
      c.height = bmp.height;
      const ctx = c.getContext("2d", { willReadFrequently: true });
      ctx.drawImage(bmp, 0, 0);
      bmp.close();
      const data = ctx.getImageData(0, 0, c.width, c.height);
      if (terrariumCache.size > 160) {
        const firstKey = terrariumCache.keys().next().value;
        terrariumCache.delete(firstKey);
      }
      terrariumCache.set(key, data);
      return data;
    } catch (_) {
      return null;
    }
  }

  function solarDirection(hourFloat, monthNum) {
    // Gudauri latitude ~42.49N
    const lat = (42.49 * Math.PI) / 180;
    const dayOfYear = [15, 45, 74, 105, 135, 166, 196, 227, 258, 288, 319, 349][(monthNum - 1) % 12];
    const decl = (23.44 * Math.PI) / 180 * Math.sin(((2 * Math.PI) / 365) * (dayOfYear - 81));
    const hourAngle = ((hourFloat - 12.0) * 15.0 * Math.PI) / 180;

    const sinAlt = Math.sin(lat) * Math.sin(decl) + Math.cos(lat) * Math.cos(decl) * Math.cos(hourAngle);
    const alt = Math.asin(Math.max(-1, Math.min(1, sinAlt)));
    const cosAz = (Math.sin(decl) - Math.sin(lat) * sinAlt) / (Math.cos(lat) * Math.cos(alt) + 1e-6);
    let az = Math.acos(Math.max(-1, Math.min(1, cosAz)));
    if (hourAngle > 0) az = 2 * Math.PI - az;

    // ENU vector pointing toward sun
    const sx = Math.cos(alt) * Math.sin(az);
    const sy = Math.cos(alt) * Math.cos(az);
    const sz = Math.sin(alt);
    return { sx, sy, sz, altDeg: (alt * 180) / Math.PI };
  }

  maplibregl.addProtocol("gudauri-overlay", async (params) => {
    try {
      const match = params.url.match(/gudauri-overlay:\/\/([^/]+)\/(\d+)\/(\d+)\/(\d+)/);
      if (!match) throw new Error("Bad gudauri-overlay URL: " + params.url);
      const mode = match[1];
      const z = parseInt(match[2], 10);
      const x = parseInt(match[3], 10);
      const y = parseInt(match[4], 10);

      const imgData = await loadTerrariumImageData(z, x, y);
      const size = 256;
      const canvas = document.createElement("canvas");
      canvas.width = size;
      canvas.height = size;
      const ctx = canvas.getContext("2d");

      if (!imgData) {
        ctx.fillStyle = lightTheme ? "#e2e8f0" : "#0f172a";
        ctx.fillRect(0, 0, size, size);
        const blob = await new Promise((res) => canvas.toBlob(res, "image/png"));
        return { data: await blob.arrayBuffer() };
      }

      const src = imgData.data;
      const out = ctx.createImageData(size, size);
      const dst = out.data;

      // Ground meters per pixel at Gudauri lat ~42.49
      const mPerPx = (156543.03392 * Math.cos((42.49 * Math.PI) / 180)) / Math.pow(2, z);
      const sun = mode === "SUN_SHADE"
        ? solarDirection(sunHour, sunMonth)
        : { sx: -0.65, sy: 0.55, sz: 0.52, altDeg: 32 };

      const elevs = new Float32Array(size * size);
      for (let i = 0; i < size * size; i++) {
        const o = i * 4;
        elevs[i] = decodeTerrariumPixel(src[o], src[o + 1], src[o + 2]);
      }

      for (let py = 0; py < size; py++) {
        const py0 = Math.max(0, py - 1);
        const py1 = Math.min(size - 1, py + 1);
        for (let px = 0; px < size; px++) {
          const px0 = Math.max(0, px - 1);
          const px1 = Math.min(size - 1, px + 1);
          const idx = py * size + px;
          const elev = elevs[idx];

          const dzdx = (elevs[py * size + px1] - elevs[py * size + px0]) / ((px1 - px0) * mPerPx);
          const dzdy = (elevs[py0 * size + px] - elevs[py1 * size + px]) / ((py1 - py0) * mPerPx);
          const slopeRad = Math.atan(Math.sqrt(dzdx * dzdx + dzdy * dzdy));
          const slopeDeg = (slopeRad * 180) / Math.PI;

          // Surface normal (-dzdx, -dzdy, 1) normalized
          const invLen = 1.0 / Math.sqrt(dzdx * dzdx + dzdy * dzdy + 1.0);
          const nx = -dzdx * invLen;
          const ny = -dzdy * invLen;
          const nz = invLen;
          const shade = Math.max(0.15, Math.min(1.0, nx * sun.sx + ny * sun.sy + nz * sun.sz));

          let r = 20, g = 30, b = 48, a = 255;

          if (mode === "ALPINE_TOPO" || mode === "SATELLITE") {
            const t = Math.max(0, Math.min(1, (elev - 1900) / 1450));
            if (lightTheme) {
              r = Math.round(188 + t * 58);
              g = Math.round(202 + t * 48);
              b = Math.round(218 + t * 34);
            } else {
              r = Math.round(22 + t * 56);
              g = Math.round(33 + t * 62);
              b = Math.round(54 + t * 70);
            }
            const mult = 0.62 + 0.48 * shade;
            r = Math.min(255, Math.round(r * mult));
            g = Math.min(255, Math.round(g * mult));
            b = Math.min(255, Math.round(b * mult));

            const mod100 = Math.abs(((elev % 100) + 100) % 100);
            const mod25 = Math.abs(((elev % 25) + 25) % 25);
            if (mod100 < 2.2) {
              r = lightTheme ? 71 : 148;
              g = lightTheme ? 85 : 163;
              b = lightTheme ? 105 : 184;
            } else if (mod25 < 1.5 && z >= 12) {
              r = Math.round(r * 0.86);
              g = Math.round(g * 0.88);
              b = Math.round(b * 0.92);
            }
          } else if (mode === "SLOPE_ANGLE") {
            const base = Math.round((lightTheme ? 185 : 42) + 45 * shade);
            r = base; g = base + 4; b = base + 12;
            if (slopeDeg >= 45) {
              r = Math.round(r * 0.25 + 168 * 0.75); g = Math.round(g * 0.25 + 85 * 0.75); b = Math.round(b * 0.25 + 247 * 0.75);
              a = 215;
            } else if (slopeDeg >= 40) {
              r = Math.round(r * 0.25 + 239 * 0.75); g = Math.round(g * 0.25 + 68 * 0.75); b = Math.round(b * 0.25 + 68 * 0.75);
              a = 205;
            } else if (slopeDeg >= 35) {
              r = Math.round(r * 0.25 + 249 * 0.75); g = Math.round(g * 0.25 + 115 * 0.75); b = Math.round(b * 0.25 + 22 * 0.75);
              a = 190;
            } else if (slopeDeg >= 30) {
              r = Math.round(r * 0.30 + 250 * 0.70); g = Math.round(g * 0.30 + 204 * 0.70); b = Math.round(b * 0.30 + 21 * 0.70);
              a = 165;
            } else if (satelliteEnabled) {
              a = 0;
            }
          } else if (mode === "ASPECT") {
            const base = Math.round((lightTheme ? 180 : 38) + 45 * shade);
            if (slopeDeg < 6) {
              r = base; g = base + 4; b = base + 10;
            } else {
              let az = (Math.atan2(-dzdx, -dzdy) * 180) / Math.PI;
              if (az < 0) az += 360;
              let cr = 56, cg = 189, cb = 248;
              if (az >= 315 || az < 45) { cr = 56; cg = 189; cb = 248; }
              else if (az >= 45 && az < 135) { cr = 52; cg = 211; cb = 153; }
              else if (az >= 135 && az < 225) { cr = 251; cg = 191; cb = 36; }
              else { cr = 244; cg = 114; cb = 182; }
              r = Math.round(base * 0.4 + cr * 0.6);
              g = Math.round(base * 0.4 + cg * 0.6);
              b = Math.round(base * 0.4 + cb * 0.6);
            }
          } else if (mode === "SUN_SHADE") {
            const sunDot = nx * sun.sx + ny * sun.sy + nz * sun.sz;
            if (sun.altDeg <= 0 || sunDot <= 0.02) {
              r = 16; g = 34; b = 68;
            } else {
              const lit = Math.min(1, sunDot * 1.15);
              r = Math.round(68 + 184 * lit);
              g = Math.round(82 + 158 * lit);
              b = Math.round(108 + 110 * lit);
            }
          }

          const outIdx = idx * 4;
          dst[outIdx] = r;
          dst[outIdx + 1] = g;
          dst[outIdx + 2] = b;
          dst[outIdx + 3] = a;
        }
      }

      ctx.putImageData(out, 0, 0);
      const blob = await new Promise((res) => canvas.toBlob(res, "image/png"));
      return { data: await blob.arrayBuffer() };
    } catch (err) {
      console.error("OVERLAY_PROTOCOL_ERR:", err && err.message ? err.message : String(err));
      throw err;
    }
  });

  const map = new maplibregl.Map({
    container: "map",
    center: [44.488, 42.490],
    zoom: 12.8,
    pitch: 58,
    bearing: -15,
    maxPitch: 80,
    minZoom: 10.5,
    maxZoom: 17.5,
    maxBounds: [
      [44.39, 42.41],
      [44.59, 42.58]
    ],
    style: {
      version: 8,
      glyphs: `${ASSET_BASE}/map/glyphs/{fontstack}/{range}.pbf`,
      sources: {
        "terrain-dem": {
          type: "raster-dem",
          tiles: [TERRARIUM_URL],
          tileSize: 256,
          encoding: "terrarium",
          minzoom: 10,
          maxzoom: 14,
          bounds: [44.435, 42.445, 44.545, 42.545]
        },
        "terrain-hillshade-dem": {
          type: "raster-dem",
          tiles: [TERRARIUM_URL],
          tileSize: 256,
          encoding: "terrarium",
          minzoom: 10,
          maxzoom: 14,
          bounds: [44.435, 42.445, 44.545, 42.545]
        },
        "terrain-overlay": {
          type: "raster",
          tiles: [`gudauri-overlay://${terrainMode}/{z}/{x}/{y}`],
          tileSize: 256,
          minzoom: 10,
          maxzoom: 14,
          bounds: [44.435, 42.445, 44.545, 42.545]
        },
        "satellite-offline": {
          type: "raster",
          tiles: [`${ASSET_BASE}/map/satellite/{z}/{x}/{y}.jpg`],
          tileSize: 256,
          minzoom: 11,
          maxzoom: 15,
          bounds: [44.435, 42.445, 44.545, 42.545]
        },
        "satellite-online": {
          type: "raster",
          tiles: ["https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}"],
          tileSize: 256,
          minzoom: 15,
          maxzoom: 17
        },
        "resort-data": {
          type: "geojson",
          data: RESORT_URL
        },
        "session-track": {
          type: "geojson",
          data: { type: "FeatureCollection", features: [] }
        },
        "session-jumps": {
          type: "geojson",
          data: { type: "FeatureCollection", features: [] }
        },
        "personal-heatmap": {
          type: "geojson",
          data: { type: "FeatureCollection", features: [] }
        },
        "planned-route": {
          type: "geojson",
          data: { type: "FeatureCollection", features: [] }
        },
        "live-rider": {
          type: "geojson",
          data: { type: "FeatureCollection", features: [] }
        },
        "highlighted-feature": {
          type: "geojson",
          data: { type: "FeatureCollection", features: [] }
        },
        "lift-status-pins": {
          type: "geojson",
          data: { type: "FeatureCollection", features: [] }
        },
        "saved-places": {
          type: "geojson",
          data: { type: "FeatureCollection", features: [] }
        },
        "ski-nav-route": {
          type: "geojson",
          data: { type: "FeatureCollection", features: [] }
        },
        "meeting-spot": {
          type: "geojson",
          data: { type: "FeatureCollection", features: [] }
        },
        "squad-members": {
          type: "geojson",
          data: { type: "FeatureCollection", features: [] }
        }
      },
      terrain: {
        source: "terrain-dem",
        exaggeration: 1.35
      },
      sky: {
        "sky-color": "#070A10",
        "sky-horizon-blend": 0.45,
        "horizon-color": "#60A5FA",
        "atmosphere-blend": 0.55
      },
      layers: [
        {
          id: "alpine-bg",
          type: "background",
          paint: { "background-color": "#070A10" }
        },
        {
          id: "terrain-hillshade",
          type: "hillshade",
          source: "terrain-hillshade-dem",
          paint: {
            "hillshade-shadow-color": "#070A10",
            "hillshade-highlight-color": "#64748B",
            "hillshade-accent-color": "#334155"
          }
        },
        {
          id: "satellite-offline-layer",
          type: "raster",
          source: "satellite-offline",
          layout: { visibility: "visible" },
          paint: { "raster-opacity": 0.96 }
        },
        {
          id: "satellite-layer",
          type: "raster",
          source: "satellite-online",
          layout: { visibility: "visible" },
          paint: { "raster-opacity": 0.96 }
        },
        {
          id: "terrain-overlay-layer",
          type: "raster",
          source: "terrain-overlay",
          layout: { visibility: "none" },
          paint: { "raster-opacity": 0.0 }
        },
        {
          id: "personal-heatmap-glow",
          type: "line",
          source: "personal-heatmap",
          paint: {
            "line-color": "#F97316",
            "line-width": ["interpolate", ["linear"], ["zoom"], 11, 2.5, 16, 6],
            "line-opacity": 0.45,
            "line-blur": 2.5
          }
        },
        {
          id: "pistes-casing",
          type: "line",
          source: "resort-data",
          filter: ["==", ["get", "featureKind"], "piste"],
          paint: {
            "line-color": "#090E1A",
            "line-width": ["interpolate", ["linear"], ["zoom"], 11, 3, 16, 7],
            "line-opacity": 0.75
          }
        },
        {
          id: "pistes-line",
          type: "line",
          source: "resort-data",
          filter: ["==", ["get", "featureKind"], "piste"],
          paint: {
            "line-color": [
              "match",
              ["get", "difficulty"],
              "novice", "#22C55E",
              "easy", "#3B82F6",
              "intermediate", "#EF4444",
              "advanced", "#E2E8F0",
              "freeride", "#A855F7",
              "#3B82F6"
            ],
            "line-width": ["interpolate", ["linear"], ["zoom"], 11, 1.8, 16, 4.5]
          }
        },
        {
          id: "lifts-line",
          type: "line",
          source: "resort-data",
          filter: ["==", ["get", "featureKind"], "lift"],
          paint: {
            "line-color": "#F59E0B",
            "line-width": ["interpolate", ["linear"], ["zoom"], 11, 1.5, 16, 3.2],
            "line-dasharray": [2.2, 1.4]
          }
        },
        {
          id: "session-track-line",
          type: "line",
          source: "session-track",
          paint: {
            "line-color": ["coalesce", ["get", "color"], "#10B981"],
            "line-width": ["interpolate", ["linear"], ["zoom"], 11, 3, 16, 6.5],
            "line-opacity": 0.95
          }
        },
        {
          id: "planned-route-line",
          type: "line",
          source: "planned-route",
          filter: ["==", ["geometry-type"], "LineString"],
          paint: {
            "line-color": "#22D3EE",
            "line-width": 4,
            "line-dasharray": [1.5, 1.2]
          }
        },
        {
          id: "planned-route-pts",
          type: "circle",
          source: "planned-route",
          filter: ["==", ["geometry-type"], "Point"],
          paint: {
            "circle-radius": 6,
            "circle-color": "#22D3EE",
            "circle-stroke-width": 2,
            "circle-stroke-color": "#070A10"
          }
        },
        {
          id: "highlighted-feature-casing",
          type: "line",
          source: "highlighted-feature",
          paint: {
            "line-color": "#070A10",
            "line-width": 10,
            "line-opacity": 0.75
          }
        },
        {
          id: "highlighted-feature-line",
          type: "line",
          source: "highlighted-feature",
          paint: {
            "line-color": "#8AB4F8",
            "line-width": 6,
            "line-opacity": 0.98
          }
        },
        {
          id: "lift-status-circle",
          type: "circle",
          source: "lift-status-pins",
          layout: { visibility: "visible" },
          paint: {
            "circle-radius": 9,
            "circle-color": ["coalesce", ["get", "color"], "#94A3B8"],
            "circle-stroke-width": 2,
            "circle-stroke-color": "#FFFFFF"
          }
        },
        {
          id: "lift-status-label",
          type: "symbol",
          source: "lift-status-pins",
          minzoom: 12.2,
          layout: {
            visibility: "visible",
            "text-field": ["get", "symbol"],
            "text-font": ["NotoSansRegular"],
            "text-size": 10,
            "text-allow-overlap": true
          },
          paint: { "text-color": "#FFFFFF" }
        },
        {
          id: "saved-places-circle",
          type: "circle",
          source: "saved-places",
          layout: { visibility: "visible" },
          paint: {
            "circle-radius": 9,
            "circle-color": "#A78BFA",
            "circle-stroke-width": 2.5,
            "circle-stroke-color": "#FFFFFF"
          }
        },
        {
          id: "saved-places-label",
          type: "symbol",
          source: "saved-places",
          layout: {
            visibility: "visible",
            "text-field": ["get", "name"],
            "text-font": ["NotoSansRegular"],
            "text-size": 12,
            "text-offset": [0, 1.3],
            "text-anchor": "top"
          },
          paint: {
            "text-color": "#F8FAFC",
            "text-halo-color": "#070A10",
            "text-halo-width": 1.5
          }
        },
        {
          id: "ski-nav-casing",
          type: "line",
          source: "ski-nav-route",
          layout: { "line-cap": "round", "line-join": "round" },
          paint: {
            "line-color": "#090E1A",
            "line-width": 9.5,
            "line-opacity": 0.92
          }
        },
        {
          id: "ski-nav-piste-line",
          type: "line",
          source: "ski-nav-route",
          filter: ["!=", ["get", "kind"], "LIFT"],
          layout: { "line-cap": "round", "line-join": "round" },
          paint: {
            "line-color": ["coalesce", ["get", "color"], "#10B981"],
            "line-width": 5.5,
            "line-opacity": 0.98
          }
        },
        {
          id: "ski-nav-lift-line",
          type: "line",
          source: "ski-nav-route",
          filter: ["==", ["get", "kind"], "LIFT"],
          layout: { "line-cap": "round", "line-join": "round" },
          paint: {
            "line-color": ["coalesce", ["get", "color"], "#F59E0B"],
            "line-width": 5.0,
            "line-dasharray": [2, 1.5],
            "line-opacity": 0.98
          }
        },
        {
          id: "meeting-spot-halo",
          type: "circle",
          source: "meeting-spot",
          layout: { visibility: "visible" },
          paint: {
            "circle-radius": 18,
            "circle-color": "rgba(245, 158, 11, 0.28)"
          }
        },
        {
          id: "meeting-spot-circle",
          type: "circle",
          source: "meeting-spot",
          layout: { visibility: "visible" },
          paint: {
            "circle-radius": 9.5,
            "circle-color": "#F59E0B",
            "circle-stroke-width": 2.5,
            "circle-stroke-color": "#FFFFFF"
          }
        },
        {
          id: "meeting-spot-label",
          type: "symbol",
          source: "meeting-spot",
          layout: {
            visibility: "visible",
            "text-field": ["get", "label"],
            "text-font": ["NotoSansRegular"],
            "text-size": 12.5,
            "text-offset": [0, -1.6],
            "text-anchor": "bottom",
            "text-allow-overlap": true
          },
          paint: {
            "text-color": "#FDE68A",
            "text-halo-color": "#090E1A",
            "text-halo-width": 2.0
          }
        },
        {
          id: "squad-members-circle",
          type: "circle",
          source: "squad-members",
          layout: { visibility: "visible" },
          paint: {
            "circle-radius": 8.5,
            "circle-color": ["coalesce", ["get", "color"], "#F97316"],
            "circle-stroke-width": 2.5,
            "circle-stroke-color": "#FFFFFF"
          }
        },
        {
          id: "squad-members-label",
          type: "symbol",
          source: "squad-members",
          layout: {
            visibility: "visible",
            "text-field": ["get", "label"],
            "text-font": ["NotoSansRegular"],
            "text-size": 11.5,
            "text-offset": [0, 1.5],
            "text-anchor": "top",
            "text-allow-overlap": true
          },
          paint: {
            "text-color": "#F8FAFC",
            "text-halo-color": "#090E1A",
            "text-halo-width": 1.8
          }
        },
        {
          id: "jump-markers",
          type: "circle",
          source: "session-jumps",
          paint: {
            "circle-radius": 7,
            "circle-color": "#F97316",
            "circle-stroke-width": 2.5,
            "circle-stroke-color": "#FFFFFF"
          }
        },
        {
          id: "live-rider-halo",
          type: "circle",
          source: "live-rider",
          paint: {
            "circle-radius": 13,
            "circle-color": "rgba(16, 185, 129, 0.28)"
          }
        },
        {
          id: "live-rider-dot",
          type: "circle",
          source: "live-rider",
          paint: {
            "circle-radius": 7,
            "circle-color": "#10B981",
            "circle-stroke-width": 2.5,
            "circle-stroke-color": "#FFFFFF"
          }
        },
        {
          id: "pistes-labels",
          type: "symbol",
          source: "resort-data",
          filter: ["==", ["get", "featureKind"], "piste"],
          minzoom: 12.6,
          layout: {
            "symbol-placement": "line-center",
            "text-font": ["NotoSansRegular"],
            "text-field": ["get", "name"],
            "text-size": 11,
            "text-allow-overlap": false
          },
          paint: {
            "text-color": "#F8FAFC",
            "text-halo-color": "#090E1A",
            "text-halo-width": 1.6
          }
        },
        {
          id: "lifts-labels",
          type: "symbol",
          source: "resort-data",
          filter: ["==", ["get", "featureKind"], "lift"],
          minzoom: 12.2,
          layout: {
            "symbol-placement": "line-center",
            "text-font": ["NotoSansRegular"],
            "text-field": ["get", "name"],
            "text-size": 11
          },
          paint: {
            "text-color": "#FCD34D",
            "text-halo-color": "#090E1A",
            "text-halo-width": 1.6
          }
        },
        {
          id: "peaks-labels",
          type: "symbol",
          source: "resort-data",
          filter: ["==", ["get", "featureKind"], "peak"],
          layout: {
            "text-font": ["NotoSansRegular"],
            "text-field": ["concat", ["get", "name"], " · ", ["to-string", ["get", "elevation"]], "m"],
            "text-size": 12
          },
          paint: {
            "text-color": "#FFFFFF",
            "text-halo-color": "#090E1A",
            "text-halo-width": 2
          }
        }
      ]
    }
  });

  function refreshOverlaySource() {
    const src = map.getSource("terrain-overlay");
    if (!src) return;
    const satVisible = terrainMode === "SATELLITE" || (satelliteEnabled && terrainMode !== "ALPINE_TOPO");
    if (map.getLayer("satellite-offline-layer")) {
      map.setLayoutProperty("satellite-offline-layer", "visibility", satVisible ? "visible" : "none");
    }
    if (map.getLayer("satellite-layer")) {
      map.setLayoutProperty("satellite-layer", "visibility", (satVisible && satelliteEnabled) ? "visible" : "none");
    }
    if (map.getLayer("terrain-overlay-layer")) {
      const overlayVisible = terrainMode !== "SATELLITE";
      map.setLayoutProperty("terrain-overlay-layer", "visibility", overlayVisible ? "visible" : "none");
      if (overlayVisible) {
        const token = `${terrainMode}-${Math.round(sunHour * 10)}-${sunMonth}-${lightTheme ? 1 : 0}-${satVisible ? 1 : 0}`;
        src.setTiles([`gudauri-overlay://${terrainMode}/{z}/{x}/{y}?v=${token}`]);
        const overlayOpacity = whenOverlayOpacity(satVisible, terrainMode);
        map.setPaintProperty("terrain-overlay-layer", "raster-opacity", overlayOpacity);
      }
    }
  }

  function whenOverlayOpacity(satVisible, mode) {
    if (!satVisible) return 1.0;
    if (mode === "ALPINE_TOPO" || mode === "SATELLITE") return 0.0;
    if (mode === "SLOPE_ANGLE") return 0.85;
    return 0.58;
  }

  function haversineM(a, b) {
    const R = 6371000;
    const dLat = ((b.lat - a.lat) * Math.PI) / 180;
    const dLon = ((b.lon - a.lon) * Math.PI) / 180;
    const s = Math.sin(dLat / 2) ** 2 +
      Math.cos((a.lat * Math.PI) / 180) * Math.cos((b.lat * Math.PI) / 180) * Math.sin(dLon / 2) ** 2;
    return 2 * R * Math.atan2(Math.sqrt(s), Math.sqrt(1 - s));
  }

  async function sampleElevationAt(lat, lon) {
    const z = 14;
    const n = 1 << z;
    const xf = ((lon + 180) / 360) * n;
    const latRad = (lat * Math.PI) / 180;
    const yf = ((1 - Math.asinh(Math.tan(latRad)) / Math.PI) / 2) * n;
    const tx = Math.floor(xf);
    const ty = Math.floor(yf);
    const imgData = await loadTerrariumImageData(z, tx, ty);
    if (!imgData) return 2400;
    const px = Math.min(255, Math.max(0, Math.floor((xf - tx) * 256)));
    const py = Math.min(255, Math.max(0, Math.floor((yf - ty) * 256)));
    const o = (py * 256 + px) * 4;
    return decodeTerrariumPixel(imgData.data[o], imgData.data[o + 1], imgData.data[o + 2]);
  }

  async function updatePlannedRouteDisplay() {
    const features = [];
    if (plannedWaypoints.length >= 2) {
      features.push({
        type: "Feature",
        geometry: {
          type: "LineString",
          coordinates: plannedWaypoints.map((w) => [w.lon, w.lat])
        }
      });
    }
    plannedWaypoints.forEach((w, i) => {
      features.push({
        type: "Feature",
        properties: { idx: i + 1 },
        geometry: { type: "Point", coordinates: [w.lon, w.lat] }
      });
    });
    const src = map.getSource("planned-route");
    if (src) src.setData({ type: "FeatureCollection", features });

    let totalDist = 0;
    let maxSlope = 0;
    for (let i = 1; i < plannedWaypoints.length; i++) {
      const a = plannedWaypoints[i - 1];
      const b = plannedWaypoints[i];
      const d = haversineM(a, b);
      totalDist += d;
      if (d > 2) {
        const slope = (Math.atan2(Math.abs(b.ele - a.ele), d) * 180) / Math.PI;
        if (slope > maxSlope) maxSlope = slope;
      }
    }
    const vert = plannedWaypoints.length >= 2
      ? Math.abs(plannedWaypoints[0].ele - plannedWaypoints[plannedWaypoints.length - 1].ele)
      : 0;

    if (window.SnowboardMapBridge && window.SnowboardMapBridge.onRouteUpdated) {
      window.SnowboardMapBridge.onRouteUpdated(
        JSON.stringify({
          waypoints: plannedWaypoints,
          distanceM: totalDist,
          verticalChangeM: vert,
          maxSlopeDeg: maxSlope
        })
      );
    }
  }

  map.on("click", async (e) => {
    if (meetingPickerActive) {
      meetingPickerActive = false;
      const lat = Number(e.lngLat.lat.toFixed(6));
      const lon = Number(e.lngLat.lng.toFixed(6));
      if (window.SnowboardMapBridge && window.SnowboardMapBridge.onMeetingPointPicked) {
        window.SnowboardMapBridge.onMeetingPointPicked(lat, lon);
      }
      return;
    }
    if (!routePlannerActive) return;
    const ele = await sampleElevationAt(e.lngLat.lat, e.lngLat.lng);
    plannedWaypoints.push({
      lat: Number(e.lngLat.lat.toFixed(6)),
      lon: Number(e.lngLat.lng.toFixed(6)),
      ele: Math.round(ele)
    });
    await updatePlannedRouteDisplay();
  });

  map.on("error", (e) => {
    const msg = e && e.error ? (e.error.message || String(e.error)) : JSON.stringify(e);
    console.error("MAPLIBRE_ERR:", msg);
  });

  map.on("load", () => {
    console.log("GUDAURI_MAP_LOADED");
    setTimeout(() => map.resize(), 150);
    if (window.SnowboardMapBridge && window.SnowboardMapBridge.onMapReady) {
      window.SnowboardMapBridge.onMapReady();
    }
  });

  map.on("idle", () => {
    console.log("GUDAURI_MAP_IDLE");
  });

  // Public API invoked from Kotlin
  window.SnowboardMapApi = {
    setTerrainMode(mode) {
      terrainMode = mode;
      refreshOverlaySource();
    },
    setSunTime(hourFloat, monthNum) {
      sunHour = hourFloat;
      sunMonth = monthNum;
      if (terrainMode === "SUN_SHADE") {
        refreshOverlaySource();
      }
    },
    setLightTheme(isLight) {
      lightTheme = !!isLight;
      if (map.getLayer("alpine-bg")) {
        map.setPaintProperty("alpine-bg", "background-color", lightTheme ? "#F1F5F9" : "#0F172A");
      }
      if (map.getLayer("pistes-line")) {
        map.setPaintProperty("pistes-line", "line-color", [
          "match",
          ["get", "difficulty"],
          "novice", lightTheme ? "#15803D" : "#22C55E",
          "easy", lightTheme ? "#1D4ED8" : "#3B82F6",
          "intermediate", lightTheme ? "#B91C1C" : "#EF4444",
          "advanced", lightTheme ? "#0F172A" : "#E2E8F0",
          "freeride", lightTheme ? "#7E22CE" : "#A855F7",
          "#3B82F6"
        ]);
      }
      refreshOverlaySource();
    },
    setSatelliteEnabled(enabled) {
      satelliteEnabled = !!enabled;
      refreshOverlaySource();
    },
    flyToSector(lat, lon, zoom, pitch, bearing) {
      const targetPitch = is3DMode ? pitch : 0;
      map.easeTo({ center: [lon, lat], zoom, pitch: targetPitch, bearing, duration: 900 });
    },
    flyToPoint(lat, lon, zoom) {
      map.easeTo({ center: [lon, lat], zoom: zoom || 15.0, duration: 700 });
    },
    resetNorth() {
      map.easeTo({ bearing: 0, duration: 400 });
    },
    highlightFeature(geoJsonStr, lat, lon, zoom) {
      const src = map.getSource("highlighted-feature");
      if (src) {
        src.setData(geoJsonStr ? JSON.parse(geoJsonStr) : { type: "FeatureCollection", features: [] });
      }
      if (geoJsonStr && lat && lon) {
        map.easeTo({ center: [lon, lat], zoom: zoom || 14.5, duration: 750 });
      }
    },
    setLiftStatusOverlay(geoJsonStr, visible) {
      const src = map.getSource("lift-status-pins");
      if (src) {
        src.setData(geoJsonStr ? JSON.parse(geoJsonStr) : { type: "FeatureCollection", features: [] });
      }
      const vis = visible ? "visible" : "none";
      if (map.getLayer("lift-status-circle")) map.setLayoutProperty("lift-status-circle", "visibility", vis);
      if (map.getLayer("lift-status-label")) map.setLayoutProperty("lift-status-label", "visibility", vis);
    },
    setSavedPlaces(geoJsonStr, visible) {
      const src = map.getSource("saved-places");
      if (src) {
        src.setData(geoJsonStr ? JSON.parse(geoJsonStr) : { type: "FeatureCollection", features: [] });
      }
      const vis = visible ? "visible" : "none";
      if (map.getLayer("saved-places-circle")) map.setLayoutProperty("saved-places-circle", "visibility", vis);
      if (map.getLayer("saved-places-label")) map.setLayoutProperty("saved-places-label", "visibility", vis);
    },
    setSquadMembers(geoJsonStr, visible) {
      const src = map.getSource("squad-members");
      if (src) {
        src.setData(geoJsonStr ? JSON.parse(geoJsonStr) : { type: "FeatureCollection", features: [] });
      }
      const vis = visible ? "visible" : "none";
      if (map.getLayer("squad-members-circle")) map.setLayoutProperty("squad-members-circle", "visibility", vis);
      if (map.getLayer("squad-members-label")) map.setLayoutProperty("squad-members-label", "visibility", vis);
    },
    setMeetingSpot(geoJsonStr, visible) {
      const src = map.getSource("meeting-spot");
      if (src) {
        src.setData(geoJsonStr ? JSON.parse(geoJsonStr) : { type: "FeatureCollection", features: [] });
      }
      const vis = visible ? "visible" : "none";
      if (map.getLayer("meeting-spot-halo")) map.setLayoutProperty("meeting-spot-halo", "visibility", vis);
      if (map.getLayer("meeting-spot-circle")) map.setLayoutProperty("meeting-spot-circle", "visibility", vis);
      if (map.getLayer("meeting-spot-label")) map.setLayoutProperty("meeting-spot-label", "visibility", vis);
    },
    setSkiNavRoute(geoJsonStr, fitBounds) {
      const src = map.getSource("ski-nav-route");
      const data = geoJsonStr ? JSON.parse(geoJsonStr) : { type: "FeatureCollection", features: [] };
      if (src) {
        src.setData(data);
      }
      if (fitBounds && data.features && data.features.length > 0) {
        const bounds = new maplibregl.LngLatBounds();
        data.features.forEach((f) => {
          if (f.geometry && f.geometry.type === "LineString") {
            f.geometry.coordinates.forEach((c) => bounds.extend(c));
          }
        });
        if (!bounds.isEmpty()) {
          map.fitBounds(bounds, { padding: 75, pitch: is3DMode ? 52 : 0, duration: 850 });
        }
      }
    },
    setMeetingPickerEnabled(enabled) {
      meetingPickerActive = !!enabled;
    },
    loadSavedRoute(waypointsJsonStr) {
      try {
        const draft = JSON.parse(waypointsJsonStr);
        if (draft && Array.isArray(draft.waypoints) && draft.waypoints.length >= 2) {
          plannedWaypoints = draft.waypoints;
          updatePlannedRouteDisplay();
          const bounds = new maplibregl.LngLatBounds();
          draft.waypoints.forEach((w) => bounds.extend([w.lon, w.lat]));
          if (!bounds.isEmpty()) {
            map.fitBounds(bounds, { padding: 70, pitch: is3DMode ? 58 : 0, duration: 800 });
          }
        }
      } catch (e) {
        console.warn("Failed to load saved route:", e);
      }
    },
    set3D(enabled) {
      is3DMode = !!enabled;
      const nextPitch = is3DMode ? 58 : 0;
      if (Math.abs(map.getPitch() - nextPitch) > 2) {
        map.easeTo({ pitch: nextPitch, duration: 450 });
      }
      return is3DMode;
    },
    toggle3D() {
      is3DMode = !(map.getPitch() > 25);
      const nextPitch = is3DMode ? 60 : 0;
      map.easeTo({ pitch: nextPitch, duration: 500 });
      return is3DMode;
    },
    setLiveLocation(lat, lon, recenter) {
      const src = map.getSource("live-rider");
      if (src) {
        src.setData({
          type: "FeatureCollection",
          features: [
            { type: "Feature", geometry: { type: "Point", coordinates: [lon, lat] } }
          ]
        });
      }
      if (recenter) {
        map.easeTo({ center: [lon, lat], duration: 500 });
      }
    },
    clearLiveLocation() {
      const src = map.getSource("live-rider");
      if (src) {
        src.setData({ type: "FeatureCollection", features: [] });
      }
    },
    setSessionTrack(trackGeoJsonStr, jumpsGeoJsonStr, fitBounds) {
      const tSrc = map.getSource("session-track");
      const jSrc = map.getSource("session-jumps");
      const trackData = JSON.parse(trackGeoJsonStr);
      if (tSrc) tSrc.setData(trackData);
      if (jSrc && jumpsGeoJsonStr) jSrc.setData(JSON.parse(jumpsGeoJsonStr));
      if (fitBounds && trackData.features && trackData.features.length > 0) {
        const bounds = new maplibregl.LngLatBounds();
        trackData.features.forEach((f) => {
          if (f.geometry.type === "LineString") {
            f.geometry.coordinates.forEach((c) => bounds.extend(c));
          }
        });
        if (!bounds.isEmpty()) {
          map.fitBounds(bounds, { padding: 60, pitch: 58, duration: 800 });
        }
      }
    },
    setPersonalHeatmap(heatmapGeoJsonStr) {
      const src = map.getSource("personal-heatmap");
      if (src) src.setData(JSON.parse(heatmapGeoJsonStr));
    },
    setRoutePlannerEnabled(enabled) {
      routePlannerActive = enabled;
      if (!enabled && plannedWaypoints.length === 0) {
        updatePlannedRouteDisplay();
      }
    },
    clearPlannedRoute() {
      plannedWaypoints = [];
      updatePlannedRouteDisplay();
    },
    loadReplay(pointsJsonStr) {
      replayPoints = JSON.parse(pointsJsonStr);
      replayIndex = 0;
      replayProgress = 0.0;
      lastNotifiedIndex = -1;
      if (replayPoints.length > 0) {
        replaySmoothBearing = replayPoints[0].bearingDeg || 0;
        replayPitchCurrent = replay3DMode ? 64 : 0;
        replayZoomCurrent = replay3DMode ? 15.0 : 14.2;
        this.renderReplayAt(0.0, true);
      }
    },
    setReplay3D(enabled) {
      replay3DMode = !!enabled;
      const targetPitch = replay3DMode ? 64 : 0;
      const targetZoom = replay3DMode ? 15.0 : 14.2;
      const targetBearing = replay3DMode ? replaySmoothBearing : 0;
      if (!replayPlaying) {
        replayPitchCurrent = targetPitch;
        replayZoomCurrent = targetZoom;
        map.easeTo({
          pitch: targetPitch,
          bearing: targetBearing,
          zoom: targetZoom,
          duration: 500
        });
      }
    },
    renderReplayAt(progressFloat, jumpCamera) {
      if (!replayPoints.length) return;
      const maxIdx = replayPoints.length - 1;
      const clamped = Math.max(0, Math.min(maxIdx, progressFloat));
      replayProgress = clamped;
      const i0 = Math.floor(clamped);
      const i1 = Math.min(maxIdx, i0 + 1);
      const frac = clamped - i0;
      const p0 = replayPoints[i0];
      const p1 = replayPoints[i1];

      const lat = p0.lat + (p1.lat - p0.lat) * frac;
      const lon = p0.lon + (p1.lon - p0.lon) * frac;

      // Shortest-angle bearing interpolation + low-pass smoothing for 3D camera
      const b0 = p0.bearingDeg || 0;
      const b1 = p1.bearingDeg || 0;
      let diff = ((b1 - b0 + 540) % 360) - 180;
      const targetBearing = (b0 + diff * frac + 360) % 360;
      let smoothDiff = ((targetBearing - replaySmoothBearing + 540) % 360) - 180;
      replaySmoothBearing = (replaySmoothBearing + smoothDiff * 0.12 + 360) % 360;

      const src = map.getSource("live-rider");
      if (src) {
        src.setData({
          type: "FeatureCollection",
          features: [{ type: "Feature", geometry: { type: "Point", coordinates: [lon, lat] } }]
        });
      }

      const targetPitch = replay3DMode ? 64 : 0;
      const targetZoom = replay3DMode ? 15.0 : 14.2;
      const camBearing = replay3DMode ? replaySmoothBearing : 0;

      if (jumpCamera) {
        replayPitchCurrent = targetPitch;
        replayZoomCurrent = targetZoom;
      } else {
        replayPitchCurrent += (targetPitch - replayPitchCurrent) * 0.14;
        replayZoomCurrent += (targetZoom - replayZoomCurrent) * 0.14;
      }

      map.jumpTo({
        center: [lon, lat],
        zoom: replayZoomCurrent,
        pitch: replayPitchCurrent,
        bearing: camBearing
      });

      replayIndex = i0;
      if (i0 !== lastNotifiedIndex) {
        lastNotifiedIndex = i0;
        if (window.SnowboardMapBridge && window.SnowboardMapBridge.onReplayTick) {
          window.SnowboardMapBridge.onReplayTick(i0);
        }
      }
    },
    seekReplay(idx) {
      if (!replayPoints.length) return;
      this.renderReplayAt(idx, true);
    },
    setReplayPlaying(playing, speedMult) {
      replayPlaying = !!playing;
      replaySpeed = speedMult || 4;
      if (replayRafId !== null) {
        cancelAnimationFrame(replayRafId);
        replayRafId = null;
      }
      if (!replayPlaying || !replayPoints.length) return;
      if (replayProgress >= replayPoints.length - 1) {
        replayProgress = 0.0;
        lastNotifiedIndex = -1;
      }

      replayLastFrameTime = performance.now();
      const stepFrame = (now) => {
        if (!replayPlaying) return;
        const dtSec = Math.min(0.1, Math.max(0.001, (now - replayLastFrameTime) / 1000.0));
        replayLastFrameTime = now;
        const pointsPerSec = replaySpeed * 0.85;
        const next = replayProgress + dtSec * pointsPerSec;
        if (next >= replayPoints.length - 1) {
          window.SnowboardMapApi.renderReplayAt(replayPoints.length - 1, false);
          replayPlaying = false;
          replayRafId = null;
          if (window.SnowboardMapBridge && window.SnowboardMapBridge.onReplayEnded) {
            window.SnowboardMapBridge.onReplayEnded();
          }
          return;
        }
        window.SnowboardMapApi.renderReplayAt(next, false);
        replayRafId = requestAnimationFrame(stepFrame);
      };
      replayRafId = requestAnimationFrame(stepFrame);
    }
  };
})();
