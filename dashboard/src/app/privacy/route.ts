export function GET() {
  return new Response(`<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Privacy Policy | Splashy Cam</title>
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
<h1>Privacy Policy</h1>
<p>Splashy Cam processes your recordings on your device. We don’t receive your clips, track you, or use advertising or analytics services.</p>
<h2>Camera and sound</h2>
<p>The rear camera records video and the microphone records sound. The front camera is off by default. On supported phones, Film me too in Scope or Front camera in Handheld records both views. Show me at the end optionally records a separate front-camera reaction with sound after you stop. For rear-only capture, turn off the dual-camera option in your current mode and Show me at the end.</p>
<h2>Motion and recording</h2>
<p>Motion helps orient the camera. Raise to Record is optional. After you lower your phone, lifting it can start a recording. Lowering it again stops an automatic recording. You can change this in Mods. Motion readings aren’t saved.</p>
<h2>Recent clips</h2>
<p>Splashy Cam keeps the unedited original, including sound, both views when enabled and any separate selfie ending, on this iPhone for 48 hours after recording. Originals are excluded from iCloud Backup. Saving, trimming, leaving review or closing the app leaves the original in Mods → Recent clips. Choose Delete now there to permanently remove it early. An open recording stays available through review and saving. Expired recordings are removed when you leave review or next open the app. Temporary exports are cleared separately.</p>
<h2>Clip labels</h2>
<p>The optional target name stays on this iPhone and is excluded from iCloud Backup. Clear it in Mods → Display to stop labeling new recordings. Each recent clip keeps its own name until the clip is removed. Edited videos show that name and, by default, the recording date and time. Hide either label in Edit → Layout before saving or sharing. This leaves the original unchanged. Anyone who receives the video can see these details.</p>
<h2>Saving and sharing</h2>
<p>Saving adds the chosen video to Photos. Landscape recordings also save a plain rear-camera copy without labels when possible. Splashy Cam asks only to add videos and doesn’t read your library. Your Photos settings may sync saved copies to iCloud. Sharing sends the exported clip to the destination you choose, which handles it under its own privacy policy.</p>
<h2>Your choices</h2>
<p>Change recording preferences in Mods. They stay on your device until you change them or delete the app. You can revoke permissions in iOS Settings and delete saved videos in Photos. Deleting the app won’t remove saved or shared copies.</p>
<h2>Support and privacy requests</h2>
<p>If you email us, we use your address, message and any attachments to handle your request. Our email provider, Google, processes that correspondence. We keep it only as long as needed to resolve the request or meet legal obligations. To ask a question or request deletion of correspondence, contact us below.</p>
<div class="box">
<strong>Contact Support</strong>
<br>
<a href="mailto:splashycam.shop@gmail.com">splashycam.shop@gmail.com</a>
</div>
</main>
<footer>
<a href="/support">App Support</a>
</footer>
</body>
</html>`, {
    headers: { "Content-Type": "text/html; charset=utf-8" },
  });
}
