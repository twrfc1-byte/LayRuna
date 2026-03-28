# Step-by-step: Test Anam WebRTC in Safari (outside the LayRuna app)

This checks whether **Anam video works in a normal browser** on the same network as your phone.  
**You do not paste the session token into Safari’s address bar.** You open a **web page** that uses the token in JavaScript.

**Time:** ~15 minutes  
**You need:** A Mac, Terminal, your Supabase **anon** key, and (optional) an iPhone on the same Wi‑Fi.

---

## Part A — Get your Supabase URL and anon key

### Step A1 — Open your secrets file

1. In Finder (or Cursor), go to your **LayRuna project folder** (the folder that contains `LayRuna.xcodeproj`, not inside `.xcodeproj`).
2. Open **`Secrets.xcconfig`** (if you don’t have it, copy from **`Secrets.template.xcconfig`** and fill in values).

### Step A2 — Copy two values (do not share them publicly)

1. Find the line that looks like:  
   `SUPABASE_URL = https://xxxxx.supabase.co`  
   Copy the **full URL** (example shape: `https://abcdefgh.supabase.co`).
2. Find the line:  
   `SUPABASE_ANON_KEY = …`  
   Copy the **entire key** (long string).

### Step A3 — Build your “functions” URL

1. Take your `SUPABASE_URL`, e.g. `https://abcdefgh.supabase.co`.
2. Replace **`.supabase.co`** with **`.functions.supabase.co`**.
3. Add **`/anam-session-token`** at the end.

**Example:**  
`https://abcdefgh.supabase.co` →  
`https://abcdefgh.functions.supabase.co/anam-session-token`

Write this **full URL** down — you’ll use it in Part B.

---

## Part B — Request a session token with `curl`

### Step B1 — Open Terminal

1. On your Mac, open **Terminal** (Spotlight: type **Terminal**, press Enter).

### Step B2 — Run `curl` (replace the three placeholders)

Paste **one** block below into Terminal. **Before pressing Enter**, edit:

- `YOUR_FUNCTIONS_URL` → the URL from Step A3 (must end with `/anam-session-token`).
- `YOUR_ANON_KEY` → paste your **SUPABASE_ANON_KEY** **twice** (same value both times).

```bash
curl -s -X POST 'YOUR_FUNCTIONS_URL' \
  -H 'Content-Type: application/json' \
  -H 'apikey: YOUR_ANON_KEY' \
  -H 'Authorization: Bearer YOUR_ANON_KEY' \
  -d '{"tutorId":"friendly","targetLanguage":"es","baseLanguage":"en","userName":"SafariTest","layerCode":"3a","sessionType":"cafe"}'
```

Press **Enter**.

### Step B3 — Read the response

1. You should see **JSON** in the terminal.
2. If you see **`error`** or **`ANAM_API_KEY`**, fix Supabase/Anam secrets first (not a Safari test issue).
3. Find a field named **`sessionToken`** or **`token`** — a **long string**.
4. **Select and copy only that string** (no quotes).  
   - Tokens expire after roughly **an hour**; if the test fails later, repeat Part B.

**Keep this token private** (don’t post it in chats, screenshots, or Git).

---

## Part C — Put the token in the test HTML file

### Step C1 — Open the test file

1. In your LayRuna repo, open:  
   **`docs/ANAM_SAFARI_WEBRTC_TEST.html`**

### Step C2 — Paste the token

1. Search for this exact text:  
   `PASTE_SESSION_TOKEN_HERE`
2. Replace **only** that placeholder with the **token** you copied in Step B3 (paste between the quotes).

**Before:**

```js
const SESSION_TOKEN = "PASTE_SESSION_TOKEN_HERE";
```

**After (example shape — use your real token):**

```js
const SESSION_TOKEN = "eyJhbGciOi...very long...";
```

3. Save the file (**File → Save**).

### Step C3 — Confirm you did not break the quotes

- The line must stay **one** string inside **double quotes** `"..."`.
- Do not add line breaks inside the token.

---

## Part D — Start a tiny web server on your Mac

Safari must load this page over **http://** from a server (double-clicking the file often breaks the Anam SDK import).

### Step D1 — Go to the `docs` folder in Terminal

```bash
cd "/path/to/your/LayRuna/docs"
```

Replace `/path/to/your/LayRuna` with your real project path.  
Example (yours will differ):

```bash
cd ~/Library/Mobile\ Documents/com~apple~CloudDocs/App\ Creations/LayRuna/docs
```

### Step D2 — Start the server

```bash
python3 -m http.server 8765
```

You should see something like: `Serving HTTP on :: port 8765`.

### Step D3 — Leave this window open

- **Do not close** Terminal while testing.
- To stop the server later: click the Terminal window and press **Ctrl + C**.

---

## Part E — Test in Safari on your Mac

### Step E1 — Open Safari

### Step E2 — Paste this in the address bar and press Enter

```
http://localhost:8765/ANAM_SAFARI_WEBRTC_TEST.html
```

### Step E3 — What to look for

- **Avatar video visible** → WebRTC works in **desktop Safari**. If the app still fails, focus on **WKWebView / iOS / audio session**.
- **Black video + text “Failed”** → Open **Develop → Show JavaScript Console** (see Step E4).
- **Safari says it can’t connect** → Server not running (Part D) or wrong port.

### Step E4 — (Optional) Enable Safari’s Develop menu

1. Safari → **Settings** → **Advanced** → enable **“Show features for web developers”** (wording may vary by macOS version).
2. Menu bar → **Develop** → **Show JavaScript Console** (or **Connect Web Inspector**).

---

## Part F — Test on your iPhone (same Wi‑Fi as the Mac)

### Step F1 — Find your Mac’s local IP address

1. On the Mac: **System Settings** → **Network** → your active connection (Wi‑Fi).
2. Note the **IP address**, e.g. `192.168.1.42`.

### Step F2 — On the iPhone, open Safari

### Step F3 — Type this URL (edit the IP)

```
http://192.168.1.42:8765/ANAM_SAFARI_WEBRTC_TEST.html
```

Use **your** Mac IP, not this example.

### Step F4 — If iOS asks for “Local Network” permission

1. Tap **Allow** (or enable **Local Network** for Safari in **Settings → Safari** / **Settings → Privacy → Local Network** if needed).

### Step F5 — Same interpretation as Mac

- Video works on **iPhone Safari** but not in **LayRuna** → likely **WKWebView / app** configuration.
- Video fails on **both** → likely **network, token, or Anam** — good evidence to send **Anam support**.

---

## Part G — After you’re done

1. In Terminal: **Ctrl + C** to stop `python3 -m http.server`.
2. **Remove the real token** from `ANAM_SAFARI_WEBRTC_TEST.html` (set back to `PASTE_SESSION_TOKEN_HERE`) so you don’t commit secrets.
3. Do **not** commit `Secrets.xcconfig` or files containing real keys.

---

## Quick troubleshooting

| Problem | What to try |
|--------|-------------|
| `curl` returns HTML or “not found” | Check `YOUR_FUNCTIONS_URL` ends with `/anam-session-token` and uses `.functions.supabase.co`. |
| `Permission denied` / connection refused on iPhone | Mac firewall: allow **incoming** for **Python** on port **8765**; same Wi‑Fi; correct IP. |
| Page loads but video black | New token (Part B); try **cellular hotspot** vs home Wi‑Fi; note errors in Web Inspector. |
| `import` / module errors | You must use `http://localhost:8765/...` or `http://IP:8765/...`, not `file:///...`. |

---

## Summary checklist

1. [ ] Copy `SUPABASE_URL` and `SUPABASE_ANON_KEY` from `Secrets.xcconfig`.
2. [ ] Build functions URL: `https://<ref>.functions.supabase.co/anam-session-token`.
3. [ ] Run `curl` → copy `sessionToken` / `token`.
4. [ ] Paste token into `docs/ANAM_SAFARI_WEBRTC_TEST.html` → Save.
5. [ ] `cd` to `docs` → `python3 -m http.server 8765`.
6. [ ] Mac Safari → `http://localhost:8765/ANAM_SAFARI_WEBRTC_TEST.html`.
7. [ ] (Optional) iPhone Safari → `http://<Mac-IP>:8765/ANAM_SAFARI_WEBRTC_TEST.html`.
8. [ ] Stop server; scrub token from HTML before git commit.
