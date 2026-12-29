export function GET() {
  return new Response(`<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>App Support | Splashy Cam</title>
<style>
:root {color:#1d2b3a;background:#fff5e1;font:17px/1.56 system-ui,sans-serif}
body {max-width:40rem;margin:auto;padding:clamp(20px,5vw,60px) 22px}
header {font-weight:850;font-size:1.3rem;display:flex;align-items:center;gap:14px}
img {border-radius:16px;border:2px solid}
h1,h2 {line-height:1.16;letter-spacing:-.028em} h1 {font-size:clamp(2rem,7vw,3.4rem);margin:.8em 0 .4em}
h2 {font-size:1.25rem;margin:1.6em 0 .4em}p {margin:0 0 .9rem}
a {color:#10456e;font-weight:700;overflow-wrap:anywhere;text-underline-offset:3px}
.box {padding:20px;background:white;border:2px solid;border-radius:20px;box-shadow:4px 4px #1d2b3a;margin:24px 4px 24px 0}
footer {margin-top:38px;padding-top:16px;border-top:2px solid #1d2b3a}
</style>
</head>
<body>
<header>
<img src="/icon.png" width="56" height="56" alt="">Splashy Cam</header>
<main>
<h1>App Support</h1>
<p>Need help with the Splashy Cam iPhone app? Email us with your iPhone model, iOS version, app version (at the bottom of Mods) and a description of what happened. Please leave out private clips and unnecessary personal information.</p>
<h2>How do I start?</h2>
<p>Enter a camera code or tap Skip, then choose Mounted for Scope or Holding my phone for Handheld. Allow camera and microphone access. Ask everyone in the shot before recording. Tap the red circle to start and the square to stop. You can use the app without a mount.</p>
<h2>How do I record with just the rear camera?</h2>
<p>If a code requests both cameras, turn off <strong>Both cameras</strong> in Mods → Clip options. Otherwise, open Mods → Advanced → Camera setup and turn off <strong>Film me too</strong> in Scope or <strong>Front camera</strong> in Handheld. Check each mode you use. In Clip options, also turn off <strong>End on me</strong>. Tap Done.</p>
<h2>How do host codes work?</h2>
<p>A four-character camera code controls clip preferences. Store checkout codes are separate. Open Mods → Host rules → Make a code for my game to share preferences. Players can review a code here or at first launch. Only Use these rules applies it. Both cameras requests front and rear recording in both modes on supported phones. End on me requests a separate selfie with sound. You can override either choice. Resetting to host settings can turn them back on. Remove or replace the code in Host rules. Codes work offline and send no clips to the host.</p>
<h2>How does Raise to Record work?</h2>
<p>It starts off. Open Mods → Advanced → Recording controls to change it for both modes. Lower the phone, then lift it to start video and sound. Lower it again to stop without a selfie ending. For a manual recording, use the shutter or an enabled volume button to stop.</p>
<h2>What do the camera indicators mean?</h2>
<p><strong>AUTO</strong> means lifting the phone can start a recording. <strong>+ SELFIE</strong> means a manual stop can start a front-camera recording with sound for up to three seconds. Tap Stop during “You’re on” to finish early. In Basic, <strong>REC</strong> means recording is underway and a circled 2 means both cameras are active. A rear-only warning means the front view is unavailable.</p>
<h2>How do I change labels?</h2>
<p>Set Date and time and Target name for new clips in Mods → Clip options. Clear the name to stop adding it. For an existing recording, open Advanced → Edit → Look and switch off the labels you want to hide. Save or share from that preview. These edits leave the original unchanged.</p>
<h2>What does Save do?</h2>
<p>Save adds the finished video to Photos. With Also save a clean copy enabled, the app also saves a plain rear-camera HD copy with the same trim, at normal speed, without labels or a selfie ending. Share sends only the selected export.</p>
<h2>Where is my recording?</h2>
<p>Open Mods → Recent clips within 48 hours. Play the original, tap Re-edit to change it, or tap Save to export with the last compatible look. Leaving review discards unsaved edits. An open clip stays available until you leave review.</p>
<h2>How do I delete an original?</h2>
<p>In Mods → Recent clips, tap Delete now and confirm. This removes the original and any selfie ending. Saved and shared copies stay where they are.</p>
<h2>Why did my recording stop?</h2>
<p>Switching apps, locking your screen, a camera interruption or low storage can stop recording. Remaining time is an estimate. Free space before recording and exporting. After a crash, reopen Splashy Cam and check Recent clips. The end may be missing and very short recordings may not be recoverable.</p>
<h2>What if my clip won’t load?</h2>
<p>Tap Try Again. If a selfie ending fails, you can continue without it. To return to the camera, tap Leave review and confirm.</p>
<h2>Why can’t I record or save?</h2>
<p>Check Splashy Cam’s permissions in iOS Settings. Recording needs Camera and Microphone access. Saving needs permission to add videos to Photos.</p>
<div class="box">
<strong>Contact Support</strong>
<br>
<a href="mailto:splashycam.shop@gmail.com">splashycam.shop@gmail.com</a>
</div>
</main>
<footer>
<a href="/privacy">Privacy Policy</a>
</footer>
</body>
</html>`, {
    headers: { "Content-Type": "text/html; charset=utf-8" },
  });
}
