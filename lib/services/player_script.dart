/// Injected into every frame of the player page. It starts playback on open, keeps
/// the user's volume, and resumes from the last position.
///
/// The app bridge only exists in the top frame, while the video usually lives in a
/// nested one, so frames talk to the top frame with postMessage and it relays.
class PlayerScript {
  static const String handlerName = 'streamkierPlayer';

  static const String source = '''
(function() {
  if (window.__streamkierPlayer) return;
  window.__streamkierPlayer = true;

  if (window.top === window) {
    var callApp = function(msg, tries) {
      var bridge = window.flutter_inappwebview;
      if (bridge && bridge.callHandler) return bridge.callHandler('$handlerName', msg);
      if (tries <= 0) return Promise.resolve(null);
      return new Promise(function(resolve) {
        setTimeout(function() { resolve(callApp(msg, tries - 1)); }, 100);
      });
    };
    window.addEventListener('message', function(e) {
      var msg = e.data && e.data.__streamkier;
      if (!msg) return;
      e.stopImmediatePropagation();
      var frame = e.source;
      callApp(msg, 50).then(function(state) {
        if (state && frame) frame.postMessage({ __streamkierState: state }, '*');
      }).catch(function() {});
    }, true);
  }

  var state = null;      // { volume, muted, position } from the app
  var asked = 0;
  var lastInput = 0;
  var lastReport = 0;
  var openedAt = Date.now();

  function send(msg) {
    try { window.top.postMessage({ __streamkier: msg }, '*'); } catch (_) {}
  }

  window.addEventListener('message', function(e) {
    var next = e.data && e.data.__streamkierState;
    if (!next || state) return;
    e.stopImmediatePropagation();
    state = next;
    scan();
  }, true);

  ['pointerdown', 'pointermove', 'pointerup', 'mousedown', 'mousemove', 'mouseup',
   'touchstart', 'touchmove', 'touchend', 'keydown', 'wheel'].forEach(function(type) {
    window.addEventListener(type, function(e) {
      if (!e.isTrusted) return;
      if ((type === 'pointermove' || type === 'mousemove') && !e.buttons) return;
      lastInput = Date.now();
    }, true);
  });

  function applyVolume(v) {
    if (Math.abs(v.volume - state.volume) > 0.005) v.volume = state.volume;
    if (v.muted !== state.muted) v.muted = state.muted;
  }

  function onVolume(v) {
    if (!state) return;
    var settled = v.__skPlaying && Date.now() - v.__skPlaying > 1500;
    if (settled && Date.now() - lastInput < 1200) {
      // The user moved the slider or pressed mute.
      state.volume = v.volume;
      state.muted = v.muted;
      send({ type: 'volume', volume: v.volume, muted: v.muted });
    } else if (v.__skFixes < 30) {
      // The site changed it by itself, usually muting so that autoplay is allowed.
      v.__skFixes++;
      applyVolume(v);
    }
  }

  function onPlaying(v) {
    if (v.__skPlaying) return;
    v.__skPlaying = Date.now();
    send({ type: 'playing' });
    if (!state) return;
    applyVolume(v);
    if (state.position > 15 && v.duration > 120 &&
        state.position < v.duration * 0.95 && v.currentTime < state.position - 5) {
      v.currentTime = state.position;
    }
  }

  function report(v, force) {
    // Short clips are ads or trailers, not the title being watched.
    if (!v.__skPlaying || !(v.duration > 120) || v.currentTime < 15) return;
    if (!force && Date.now() - lastReport < 5000) return;
    lastReport = Date.now();
    send({ type: 'progress', position: v.currentTime, duration: v.duration });
  }

  function track(v) {
    if (v.__skTracked) return;
    v.__skTracked = true;
    v.__skFixes = 0;
    v.addEventListener('volumechange', function() { onVolume(v); });
    v.addEventListener('playing', function() { onPlaying(v); });
    v.addEventListener('timeupdate', function() { report(v, false); });
    v.addEventListener('pause', function() { report(v, true); });
    window.addEventListener('pagehide', function() { report(v, true); });
    if (!v.paused && v.readyState > 2) onPlaying(v);
  }

  function scan() {
    var videos = document.querySelectorAll('video');
    if (!videos.length) return;
    if (!state) {
      // Ask again if the reply got lost, but not on every pass.
      if (Date.now() - asked > 2000) { asked = Date.now(); send({ type: 'hello' }); }
      return;
    }
    videos.forEach(function(v) {
      track(v);
      if (v.__skPlaying) return;
      applyVolume(v);
      // Stop once the user takes over, so a deliberate pause is respected.
      if (v.paused && !v.ended && lastInput === 0 && (v.currentSrc || v.src) &&
          Date.now() - openedAt < 60000) {
        var started = v.play();
        if (started && started.catch) started.catch(function() {});
      }
    });
  }

  setInterval(scan, 500);
})();
''';
}
