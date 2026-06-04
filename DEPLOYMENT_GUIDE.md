# Corto Deployment Guide

One-shot deployment of the **Corto** reference implementation from [agntcy/coffeeagntcy](https://github.com/agntcy/coffeeagntcy) to a Linode cloud instance. The script handles everything: provisioning the server, installing Docker, cloning the repo, configuring your OpenAI key, starting the full stack, and verifying it works.

---

## What you'll get

A working Corto deployment with:

- **UI** at `http://<your-ip>:3000` — submit prompts to a coffee-sommelier agent
- **Exchange API** at `http://<your-ip>:8000` — REST endpoint for the agent
- **Grafana** at `http://<your-ip>:3001` — observability dashboards
- 11 Docker containers: UI, exchange-server, farm-server, SLIM, NATS, ClickHouse, Grafana, OTel collector, MCE API + engine

Total deploy time: **~10-15 minutes** start to finish.

Cost: **~$0.03/hr** (~$24/month) for the default `g6-standard-2` (4 GB RAM, 2 CPU) plan. **Remember to delete the instance when done** — the script prints the delete command at the end.

---

## Prerequisites

### 1. A Linode account
Sign up at [linode.com](https://www.linode.com/) if you don't have one. New accounts may be limited to smaller instance plans by default; the script uses `g6-standard-2` which is available to all accounts.

### 2. An OpenAI API key
Get one at [platform.openai.com/api-keys](https://platform.openai.com/api-keys). The script expects an `sk-proj-...` style key (~150-180 characters). Make sure your key has access to `gpt-4o-mini` (the default model). You'll need a small amount of credit on your OpenAI account.

### 3. A Bash shell
- **macOS / Linux:** already have it
- **Windows:** install [Git for Windows](https://git-scm.com/download/win) and use Git Bash, OR use WSL2

### 4. Python and the Linode CLI

```bash
pip install linode-cli
linode-cli configure
```

The `configure` step will:
- Open a browser to authenticate with Linode
- Prompt you to set defaults (region, instance type, image — these can be anything; the script overrides them)
- Save your token to `~/.config/linode-cli`

### 5. Required tools
The script uses these and they should already be installed:
- `ssh`, `ssh-keygen`, `openssl`, `curl`, `awk`, `sed`, `grep`

---

## Deployment Steps

### Step 1: Download the script

Save `deploy-corto.sh` to a working directory on your machine.

### Step 2: Fix line endings (Windows users only)

If you downloaded the script on Windows or via OneDrive, run this once to convert line endings:

```bash
sed -i 's/\r$//' deploy-corto.sh
```

(The script has a built-in check that will tell you if this step is needed.)

### Step 3: Make it executable

```bash
chmod +x deploy-corto.sh
```

### Step 4: Run the script

**Default (g6-standard-2, us-east):**
```bash
bash deploy-corto.sh
```

**Custom plan and region:**
```bash
bash deploy-corto.sh g6-standard-4 us-west
```

Common plan options:
- `g6-standard-2` — 4 GB RAM, 2 CPU (default, recommended minimum)
- `g6-standard-4` — 8 GB RAM, 4 CPU (more headroom)
- `g6-dedicated-4` — 8 GB RAM, 4 dedicated CPU (faster, costs more)

### Step 5: Follow the prompts

The script will ask you for two things:

1. **Confirmation to proceed** (billable resource warning) — press Enter
2. **OpenAI API key** — paste your `sk-proj-...` key. Input is hidden. The script reports the character length after; if it shows something wildly different from ~150-180, abort with Ctrl+C and try again (some terminals duplicate pasted text).

After that, sit back. The script runs through 6 stages:

```
[1/6] Creating SSH key...           ~5 sec
[2/6] Creating Linode instance...   ~30 sec
[3/6] Waiting for instance to boot... ~3 min
[4/6] Waiting for SSH...            ~30 sec
[5/6] Installing Docker & Corto...  ~5-8 min   ← the slow part
[6/6] Verifying services...         ~10 sec
```

### Step 6: When it finishes

You'll see a summary block like:

```
🎉 CORTO DEPLOYMENT COMPLETE
📋 Instance Details:
   Instance ID:   12345678
   Public IP:     203.0.113.42
   ...
🌐 Access URLs:
   ✅ UI:                 http://203.0.113.42:3000
   ✅ API docs:           http://203.0.113.42:8000/docs
   ✅ Suggested prompts:  working
   ✅ Agent:              responding
```

All four ✅ check marks mean everything works. Open the UI in your browser.

---

## First-time UI access

1. Open the **UI URL** in your browser
2. **Hard-refresh** with **Ctrl+Shift+R** (or Cmd+Shift+R on Mac) the first time — this clears any cached JS bundle from previous sessions and ensures you get the freshly-built one
3. You should see three suggested prompts at the bottom (something like "What are the flavor profiles of Ethiopian coffee?")
4. Click one, or type your own coffee question, and submit
5. The Supervisor Agent → Grader Agent flow lights up and you get a sommelier-style response

---

## Verifying it works

From your laptop:

```bash
curl -X POST http://<YOUR-IP>:8000/agent/prompt \
  -H "Content-Type: application/json" \
  -d '{"prompt": "What are the flavor notes of Ethiopian coffee?"}'
```

You should get a JSON response with a `response` field containing a coffee description.

From the server (SSH in first):

```bash
ssh -i corto-<timestamp> root@<YOUR-IP>
cd /opt/coffeeagntcy/coffeeAGNTCY/coffee_agents/corto
docker compose ps        # all containers should be "Up"
docker compose logs -f   # live tail of all logs
```

---

## What if a check shows ⏳ instead of ✅?

Some services take a bit longer to fully connect. If the **Agent** check shows ⏳ but everything else is ✅, wait 60 seconds and try the curl test again — the farm agent's SLIM handshake can take a moment.

If checks stay broken after 2-3 minutes:

```bash
# SSH in
ssh -i corto-<timestamp> root@<YOUR-IP>
cd /opt/coffeeagntcy/coffeeAGNTCY/coffee_agents/corto

# Check what's running
docker compose ps

# Check the agent's logs
docker compose logs farm-server --tail=50
docker compose logs exchange-server --tail=50
```

Common things to look for:
- `litellm.AuthenticationError` → OpenAI key is wrong or paste was corrupted; re-run script
- `No transport registered` → restart the agents: `docker compose up -d --force-recreate farm-server exchange-server`
- `429 Too Many Requests` → your OpenAI account is rate-limited or out of credit

---

## Cleaning up — IMPORTANT

The instance bills by the hour while it exists. **Delete it when you're done:**

```bash
linode-cli linodes delete <INSTANCE_ID>
```

The instance ID is printed at the top of the deployment summary. You can also list all your instances:

```bash
linode-cli linodes list
```

This removes the server entirely. If you want to keep the server but stop the containers (saving on OpenAI usage):

```bash
ssh -i corto-<timestamp> root@<YOUR-IP>
cd /opt/coffeeagntcy/coffeeAGNTCY/coffee_agents/corto
docker compose down
```

---

## Troubleshooting

### "Linode CLI not found"
Install it: `pip install linode-cli` and run `linode-cli configure`.

### "A limit on your account is preventing the deployment"
Your Linode account isn't approved for the plan size. Either:
- Use a smaller plan: `bash deploy-corto.sh g6-nanode-1` (cheapest, but may run out of memory)
- Open a Linode support ticket asking for the plan to be enabled

### "API key length looks unusual"
Your terminal duplicated the pasted key. Try one of these:
- Right-click to paste instead of Ctrl+Shift+V
- Type/paste into a text file first, then `cat file | tr -d '\r\n' | xclip` then paste
- Use a different terminal (e.g. Windows Terminal instead of Git Bash)

### "UI shows 'Loading suggested prompts' forever"
**Hard-refresh** the browser with Ctrl+Shift+R, or open the URL in an incognito/private window. The cached JS bundle from a previous deployment may be stuck.

### SSH connection refused / hangs
Wait another minute and retry — Linode SSH can take a moment to be ready even after the instance reports as running.

### Script gets stuck at [5/6]
The Docker install or repo clone can briefly stall on slow network. Wait 10+ minutes before assuming it's frozen. Watch logs in another terminal:
```bash
ssh -i corto-<timestamp> root@<YOUR-IP> "tail -f /var/log/syslog"
```

---

## What the script does under the hood

For the curious — here's the high level:

1. **Generates an SSH keypair locally** (`corto-<timestamp>` files in your working directory)
2. **Creates a Linode instance** via the CLI: Ubuntu 22.04, with your SSH public key authorized
3. **Waits for the instance to boot and SSH to be ready**
4. **Connects over SSH and runs a remote setup script:**
   - Installs Docker (`get.docker.com`) and git
   - Clones `agntcy/coffeeagntcy` to `/opt`
   - Writes `.env` with your OpenAI key and the right transport settings (`SLIM` uppercase, correct service endpoints)
   - Patches `docker-compose.yaml` so the UI container has `VITE_EXCHANGE_APP_API_URL` pointing at the public IP (not 127.0.0.1)
   - Runs `docker compose up -d`
   - **Critical step:** deletes the UI container's cached `dist/` folder and forces a fresh `npm run build` inside the container, so the JS bundle gets baked with the correct API URL. The pre-built ghcr.io image ships with `127.0.0.1` hardcoded, which is why this step is necessary.
5. **Verifies the deployment** by curling the UI, API, suggested-prompts, and agent endpoints

---

## Files created by the script

In your working directory:

- `corto-<timestamp>` — SSH private key (keep secret, don't commit)
- `corto-<timestamp>.pub` — SSH public key

You'll need the private key to SSH into the instance later, so don't delete it until you've deleted the instance.

If you're putting this in a git repo, add to `.gitignore`:

```
corto-*
```

---

## More info

- **Corto repo:** https://github.com/agntcy/coffeeagntcy
- **AGNTCY project:** https://agntcy.org
- **Linode CLI docs:** https://www.linode.com/docs/products/tools/cli/get-started/
- **OpenAI API keys:** https://platform.openai.com/api-keys
