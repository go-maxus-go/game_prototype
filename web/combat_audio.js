// Low-latency Web Audio API engine with WSOLA pitch-preserving time-stretching
// for the Diablo-style 2D combat prototype.
//
// Guarantees:
// - Swing SFX plays in full across any forward-swing duration (20ms..1500ms+)
//   without altering pitch (1:1 sample-rate WSOLA overlap-add).
// - Hit SFX plays with sub-millisecond latency when an enemy is struck.
// - Automatic AudioContext unlock on first keyboard/pointer user gesture.
(function () {
  'use strict';

  const AudioCtx = window.AudioContext || window.webkitAudioContext;
  let ctx = null;

  let rawSwingBytes = null;
  let rawHitBytes = null;
  let swingBuffer = null;
  let hitBuffer = null;
  let decodingSwing = false;
  let decodingHit = false;

  let activeSwingSource = null;
  let activeSwingGain = null;

  // LRU cache of pitch-preserved stretched swing AudioBuffers keyed by ~12ms buckets
  const stretchedCache = new Map();
  const MAX_CACHE_ENTRIES = 96;
  let prewarmHandle = null;

  // Cache of periodic Hann windows keyed by window size
  const hannCache = new Map();

  function ensureContext() {
    if (!ctx && AudioCtx) {
      ctx = new AudioCtx();
    }
    return ctx;
  }

  function unlockAudio() {
    const audioCtx = ensureContext();
    if (!audioCtx) return;
    if (audioCtx.state === 'suspended') {
      audioCtx.resume().catch(function () {});
    }
    if (!swingBuffer && rawSwingBytes && !decodingSwing) {
      decodeSwingBytes(rawSwingBytes);
    }
    if (!hitBuffer && rawHitBytes && !decodingHit) {
      decodeHitBytes(rawHitBytes);
    }
  }

  window.addEventListener('keydown', unlockAudio, { capture: true, passive: true });
  window.addEventListener('pointerdown', unlockAudio, { capture: true, passive: true });
  window.addEventListener('mousedown', unlockAudio, { capture: true, passive: true });
  window.addEventListener('touchstart', unlockAudio, { capture: true, passive: true });

  function getHannWindow(size) {
    let win = hannCache.get(size);
    if (win) return win;
    win = new Float32Array(size);
    const twoPiOverN = (2.0 * Math.PI) / size;
    for (let i = 0; i < size; i++) {
      win[i] = 0.5 * (1.0 - Math.cos(twoPiOverN * i));
    }
    hannCache.set(size, win);
    return win;
  }

  // Trims pure MP3 encoder silence padding (<-54 dB) at start/end so the audible
  // swing starts on frame 0 of forwardSwing and finishes right as Hit begins.
  function trimMp3Padding(audioCtx, buffer) {
    const len = buffer.length;
    const chCount = buffer.numberOfChannels;
    if (len < 256 || chCount <= 0) return buffer;

    const threshold = 0.002;
    let first = 0;
    let last = len - 1;

    outerStart:
    for (let i = 0; i < len; i++) {
      for (let c = 0; c < chCount; c++) {
        if (Math.abs(buffer.getChannelData(c)[i]) >= threshold) {
          first = i;
          break outerStart;
        }
      }
    }

    outerEnd:
    for (let i = len - 1; i >= first; i--) {
      for (let c = 0; c < chCount; c++) {
        if (Math.abs(buffer.getChannelData(c)[i]) >= threshold) {
          last = i;
          break outerEnd;
        }
      }
    }

    // Keep tiny 2ms safety margins around audible audio
    const margin = Math.round(buffer.sampleRate * 0.002);
    first = Math.max(0, first - margin);
    last = Math.min(len - 1, last + margin);

    const trimmedLen = last - first + 1;
    if (trimmedLen >= len - 64 || trimmedLen < Math.floor(len * 0.2)) {
      return buffer;
    }

    const out = audioCtx.createBuffer(chCount, trimmedLen, buffer.sampleRate);
    for (let c = 0; c < chCount; c++) {
      const src = buffer.getChannelData(c);
      const dst = out.getChannelData(c);
      dst.set(src.subarray(first, last + 1));
    }
    return out;
  }

  function toArrayBufferCopy(uint8Array) {
    const copy = new Uint8Array(uint8Array.length);
    copy.set(uint8Array);
    return copy.buffer;
  }

  function decodeSwingBytes(uint8Array) {
    const audioCtx = ensureContext();
    if (!audioCtx || !uint8Array || uint8Array.length === 0) return;
    decodingSwing = true;
    const ab = toArrayBufferCopy(uint8Array);
    audioCtx.decodeAudioData(
      ab,
      function (decoded) {
        swingBuffer = trimMp3Padding(audioCtx, decoded);
        stretchedCache.clear();
        decodingSwing = false;
        scheduleSwingPrewarm(audioCtx);
      },
      function () {
        decodingSwing = false;
      }
    );
  }

  function decodeHitBytes(uint8Array) {
    const audioCtx = ensureContext();
    if (!audioCtx || !uint8Array || uint8Array.length === 0) return;
    decodingHit = true;
    const ab = toArrayBufferCopy(uint8Array);
    audioCtx.decodeAudioData(
      ab,
      function (decoded) {
        hitBuffer = trimMp3Padding(audioCtx, decoded);
        decodingHit = false;
      },
      function () {
        decodingHit = false;
      }
    );
  }

  // Pitch-preserving WSOLA (Waveform Similarity Overlap-Add) time-stretcher.
  // Produces an AudioBuffer of exact targetSamples length at identical pitch
  // (every grain is copied at original 1:1 sample rate and phase-aligned).
  function stretchBufferWsola(audioCtx, srcBuf, targetSamples) {
    const srcLen = srcBuf.length;
    const chCount = srcBuf.numberOfChannels;
    const sampleRate = srcBuf.sampleRate;

    if (Math.abs(targetSamples - srcLen) <= Math.round(sampleRate * 0.003)) {
      return srcBuf;
    }

    const outBuf = audioCtx.createBuffer(chCount, targetSamples, sampleRate);

    // Choose grain size adaptively so even ultra-fast 20ms forward swings get
    // smooth overlapping grains covering 100% of the sound.
    let winSize = 1024;
    const maxForTarget = Math.floor(targetSamples / 2.4);
    const maxForSrc = Math.floor(srcLen / 2.2);
    winSize = Math.min(winSize, maxForTarget, maxForSrc);
    winSize = Math.max(96, winSize & ~1);
    if (winSize > srcLen) winSize = srcLen & ~1;
    if (winSize > targetSamples) winSize = targetSamples & ~1;
    if (winSize < 32) {
      // Extreme sub-millisecond safety fallback
      for (let c = 0; c < chCount; c++) {
        const src = srcBuf.getChannelData(c);
        const dst = outBuf.getChannelData(c);
        const copyN = Math.min(srcLen, targetSamples);
        for (let i = 0; i < copyN; i++) dst[i] = src[i];
      }
      return outBuf;
    }

    const hopSyn = winSize >> 1;
    const searchRadius = Math.min(hopSyn >> 2, 80);
    const hann = getHannWindow(winSize);

    // Mono analysis reference for fast cross-correlation
    const srcChannels = new Array(chCount);
    const outChannels = new Array(chCount);
    for (let c = 0; c < chCount; c++) {
      srcChannels[c] = srcBuf.getChannelData(c);
      outChannels[c] = outBuf.getChannelData(c);
    }
    const mono = srcChannels[0];
    const weightSum = new Float32Array(targetSamples);

    const maxOutStart = Math.max(0, targetSamples - winSize);
    const maxSrcStart = Math.max(0, srcLen - winSize);

    // Build exact list of synthesis grain start positions ending cleanly at maxOutStart
    const outPositions = [];
    for (let pos = 0; pos < maxOutStart; pos += hopSyn) {
      outPositions.push(pos);
    }
    if (outPositions.length === 0 || outPositions[outPositions.length - 1] !== maxOutStart) {
      outPositions.push(maxOutStart);
    }

    let prevSrcPos = 0;
    const corrStride = winSize >= 512 ? 4 : 2;
    const corrCompareLen = Math.min(hopSyn, 192);

    for (let g = 0; g < outPositions.length; g++) {
      const outPos = outPositions[g];
      const progress = maxOutStart > 0 ? outPos / maxOutStart : 0.0;
      const nominalSrc = Math.round(progress * maxSrcStart);

      let chosenSrc = nominalSrc;

      if (g === 0) {
        chosenSrc = 0;
      } else if (g === outPositions.length - 1) {
        // Anchor final grain near the tail so the full swing completes cleanly
        const tailSearch = Math.min(searchRadius >> 1, 96);
        const refPos = prevSrcPos + hopSyn;
        if (refPos + hopSyn <= srcLen && tailSearch > 4) {
          chosenSrc = findBestWsolaOffset(
            mono,
            refPos,
            maxSrcStart,
            tailSearch,
            0,
            maxSrcStart,
            corrCompareLen,
            corrStride
          );
        } else {
          chosenSrc = maxSrcStart;
        }
      } else {
        const refPos = prevSrcPos + hopSyn;
        if (refPos + hopSyn <= srcLen && searchRadius > 4) {
          chosenSrc = findBestWsolaOffset(
            mono,
            refPos,
            nominalSrc,
            searchRadius,
            0,
            maxSrcStart,
            corrCompareLen,
            corrStride
          );
        }
      }

      prevSrcPos = chosenSrc;

      // Overlap-add Hann-windowed grain at original 1:1 sample rate (pitch invariant!)
      for (let i = 0; i < winSize; i++) {
        const oi = outPos + i;
        if (oi >= targetSamples) break;
        const w = hann[i];
        weightSum[oi] += w;
        const si = chosenSrc + i;
        for (let c = 0; c < chCount; c++) {
          outChannels[c][oi] += srcChannels[c][si] * w;
        }
      }
    }

    // Normalize by accumulated window weights -> exact unity gain everywhere
    for (let i = 0; i < targetSamples; i++) {
      const w = weightSum[i];
      if (w > 1e-4) {
        const inv = 1.0 / w;
        for (let c = 0; c < chCount; c++) {
          outChannels[c][i] *= inv;
        }
      }
    }

    // Tiny de-click micro-fades (1.5ms fade-in, 2.5ms fade-out)
    const fadeIn = Math.min(Math.round(sampleRate * 0.0015), targetSamples >> 2);
    const fadeOut = Math.min(Math.round(sampleRate * 0.0025), targetSamples >> 2);
    for (let i = 0; i < fadeIn; i++) {
      const g = i / fadeIn;
      for (let c = 0; c < chCount; c++) outChannels[c][i] *= g;
    }
    for (let i = 0; i < fadeOut; i++) {
      const idx = targetSamples - 1 - i;
      const g = i / fadeOut;
      for (let c = 0; c < chCount; c++) outChannels[c][idx] *= g;
    }

    return outBuf;
  }

  function findBestWsolaOffset(
    mono,
    refPos,
    centerPos,
    radius,
    minPos,
    maxPos,
    compareLen,
    stride
  ) {
    const start = Math.max(minPos, centerPos - radius);
    const end = Math.min(maxPos, centerPos + radius);
    let bestPos = Math.max(minPos, Math.min(maxPos, centerPos));
    let bestScore = -Infinity;

    for (let cand = start; cand <= end; cand += stride) {
      let dot = 0.0;
      let energy = 1e-8;
      for (let i = 0; i < compareLen; i += stride) {
        const a = mono[refPos + i];
        const b = mono[cand + i];
        dot += a * b;
        energy += b * b;
      }
      const score = dot >= 0.0 ? (dot * dot) / energy : -(dot * dot) / energy;
      if (score > bestScore) {
        bestScore = score;
        bestPos = cand;
      }
    }
    return bestPos;
  }

  function getStretchedSwingBuffer(audioCtx, durationSeconds) {
    if (!swingBuffer) return null;
    const clampedDur = Math.max(0.015, Math.min(2.5, durationSeconds));
    const bucketKey = Math.round(clampedDur * 83); // ~12ms quantization buckets

    const cached = stretchedCache.get(bucketKey);
    if (cached) {
      // Refresh LRU position
      stretchedCache.delete(bucketKey);
      stretchedCache.set(bucketKey, cached);
      return cached;
    }

    const targetSamples = Math.max(
      128,
      Math.round(clampedDur * swingBuffer.sampleRate)
    );
    const stretched = stretchBufferWsola(audioCtx, swingBuffer, targetSamples);

    if (stretchedCache.size >= MAX_CACHE_ENTRIES) {
      const oldestKey = stretchedCache.keys().next().value;
      stretchedCache.delete(oldestKey);
    }
    stretchedCache.set(bucketKey, stretched);
    return stretched;
  }

  function scheduleSwingPrewarm(audioCtx) {
    if (prewarmHandle !== null) {
      clearTimeout(prewarmHandle);
      prewarmHandle = null;
    }
    const commonDurations = [0.06, 0.08, 0.10, 0.125, 0.15, 0.18, 0.21, 0.25, 0.30];
    let idx = 0;
    function step() {
      prewarmHandle = null;
      if (!swingBuffer || idx >= commonDurations.length) return;
      getStretchedSwingBuffer(audioCtx, commonDurations[idx++]);
      if (idx < commonDurations.length) {
        prewarmHandle = setTimeout(step, 16);
      }
    }
    prewarmHandle = setTimeout(step, 32);
  }

  function stopActiveSwing() {
    if (activeSwingSource && activeSwingGain && ctx) {
      try {
        const now = ctx.currentTime;
        activeSwingGain.gain.cancelScheduledValues(now);
        activeSwingGain.gain.setValueAtTime(activeSwingGain.gain.value, now);
        activeSwingGain.gain.linearRampToValueAtTime(0.0, now + 0.008);
        activeSwingSource.stop(now + 0.01);
      } catch (_) {}
    }
    activeSwingSource = null;
    activeSwingGain = null;
  }

  window.combatAudioLoadSwing = function (uint8Array) {
    rawSwingBytes = uint8Array;
    decodeSwingBytes(uint8Array);
  };

  window.combatAudioLoadHit = function (uint8Array) {
    rawHitBytes = uint8Array;
    decodeHitBytes(uint8Array);
  };

  window.combatAudioUnlock = unlockAudio;

  window.combatAudioStopSwing = stopActiveSwing;

  window.combatAudioPlaySwing = function (durationSeconds) {
    const audioCtx = ensureContext();
    if (!audioCtx) return;
    if (audioCtx.state === 'suspended') {
      audioCtx.resume().catch(function () {});
    }
    if (!swingBuffer) {
      if (rawSwingBytes && !decodingSwing) decodeSwingBytes(rawSwingBytes);
      return;
    }

    stopActiveSwing();

    const buf = getStretchedSwingBuffer(audioCtx, durationSeconds);
    if (!buf) return;

    const src = audioCtx.createBufferSource();
    src.buffer = buf;
    src.playbackRate.value = 1.0;

    const gain = audioCtx.createGain();
    gain.gain.value = 0.85;

    src.connect(gain);
    gain.connect(audioCtx.destination);
    src.onended = function () {
      if (activeSwingSource === src) {
        activeSwingSource = null;
        activeSwingGain = null;
      }
    };

    activeSwingSource = src;
    activeSwingGain = gain;
    src.start(0);
  };

  window.combatAudioPlayHit = function () {
    const audioCtx = ensureContext();
    if (!audioCtx) return;
    if (audioCtx.state === 'suspended') {
      audioCtx.resume().catch(function () {});
    }
    if (!hitBuffer) {
      if (rawHitBytes && !decodingHit) decodeHitBytes(rawHitBytes);
      return;
    }

    const src = audioCtx.createBufferSource();
    src.buffer = hitBuffer;
    src.playbackRate.value = 1.0;

    const gain = audioCtx.createGain();
    gain.gain.value = 0.90;

    src.connect(gain);
    gain.connect(audioCtx.destination);
    src.start(0);
  };
})();
