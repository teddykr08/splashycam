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
<p>Need help with the Splashy Cam iPhone app? Email us with your iPhone model, iOS version and a description of what happened. You can find your app version at the bottom of Mods. Please leave out private clips and personal information you don’t need to share.</p>
<h2>How do I record with just the rear camera?</h2>
<p>Tap the gear, select Off under Front camera and tap Done. On compatible phones, Bubble and Split show and record both views.</p>
<h2>How does Raise to Record work?</h2>
<p>When prompted, choose <strong>Enable</strong> to record automatically or <strong>Maybe Later</strong> to record manually. Splashy Cam remembers your choice. To change it, tap the gear and switch Raise to Record on or off in Mods.</p>
<p>With Raise to Record on, lower your phone, then lift it to start recording video and sound. Lower it again to stop.</p>
<h2>What if my clip won’t load?</h2>
<p>Splashy Cam retries once automatically. If the preview still won’t load, tap <strong>Try Again</strong> to keep your edits and retry. Stay in the app if you want to keep trying. Unsaved clips are temporary and are cleared when the app launches again.</p>
<p>To return to the camera without saving, tap <strong>Discard Clip</strong> and confirm. Choose <strong>Cancel</strong> to keep the clip open.</p>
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
