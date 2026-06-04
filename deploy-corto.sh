#!/bin/bash
#
# Corto on Linode — one-shot deployment
# -------------------------------------
# Spins up a Linode instance, installs Docker, clones the agntcy/coffeeagntcy
# repo, configures Corto with your OpenAI key, and starts the full stack
# (UI, exchange, farm agent, SLIM, NATS, ClickHouse, Grafana, OTel).
#
# Prereqs:
#   - Linode account with API token configured
#   - Linode CLI: `pip install linode-cli && linode-cli configure`
#   - OpenAI API key (sk-proj-... format)
#   - Bash (macOS / Linux / WSL / Git Bash)
#
# Usage:
#   bash deploy-corto.sh                       # default: g6-standard-2, us-east
#   bash deploy-corto.sh g6-standard-4 us-west # custom plan/region
#
# Cost: ~$0.03/hour while running. Delete when done — see final output for the
# command, or just run: linode-cli linodes delete <INSTANCE_ID>

set -e

# Reject Windows line endings — they break heredocs in non-obvious ways
if grep -q $'\r' "$0" 2>/dev/null; then
    echo "❌ This script has Windows (CRLF) line endings. Run:"
    echo "   sed -i 's/\\r\$//' $0"
    exit 1
fi

echo "🚀 Corto Linode Deployment"
echo "=========================="
echo ""
echo "⚠️  This will create a billable Linode instance (~\$0.03/hr)."
echo "   Press Ctrl+C now to cancel, or Enter to continue."
read -r

# Check Linode CLI
if ! command -v linode-cli &> /dev/null; then
    echo "❌ Linode CLI not found. Install with: pip install linode-cli"
    echo "   Then run: linode-cli configure"
    exit 1
fi

# Get OpenAI Key — strip whitespace/CR to avoid paste corruption on Windows terminals
read -srp "Enter OpenAI API Key (sk-proj-...): " RAW_KEY
echo ""
OPENAI_API_KEY=$(echo -n "$RAW_KEY" | tr -d '[:space:]\r')
KEY_LEN=${#OPENAI_API_KEY}
echo "API key length: $KEY_LEN chars"
if [ "$KEY_LEN" -lt 50 ] || [ "$KEY_LEN" -gt 250 ]; then
    echo "⚠️  Warning: key length looks unusual (expected ~150-180 chars)."
    echo "    If your paste was duplicated, abort with Ctrl+C and rerun."
    sleep 3
fi

INSTANCE_TYPE="${1:-g6-standard-2}"
REGION="${2:-us-east}"
DEPLOYMENT_ID=$(date +%s)
SSH_KEY="corto-${DEPLOYMENT_ID}"

echo ""
echo "[1/6] Creating SSH key..."
ssh-keygen -t rsa -b 4096 -f "$SSH_KEY" -N "" -q
echo "✅ SSH key created: $SSH_KEY"

echo ""
echo "[2/6] Creating Linode instance..."
echo "      Type:   $INSTANCE_TYPE"
echo "      Region: $REGION"

ROOT_PASS=$(openssl rand -base64 32 | tr -d "=+/" | cut -c1-25)

INSTANCE_ID=$(linode-cli linodes create \
    --type "$INSTANCE_TYPE" \
    --region "$REGION" \
    --image "linode/ubuntu22.04" \
    --label "corto-$DEPLOYMENT_ID" \
    --root_pass "$ROOT_PASS" \
    --authorized_keys "$(cat ${SSH_KEY}.pub)" \
    --text --no-headers --format="id")

if [ -z "$INSTANCE_ID" ]; then
    echo "❌ Failed to create Linode instance. Check your CLI auth and plan limits."
    exit 1
fi

echo "✅ Instance ID: $INSTANCE_ID"

echo ""
echo "[3/6] Waiting for instance to boot..."
for i in {1..60}; do
    STATUS=$(linode-cli linodes view "$INSTANCE_ID" --text --no-headers --format="status" 2>/dev/null || echo "")
    if [ "$STATUS" = "running" ]; then
        break
    fi
    sleep 3
done

LINODE_IP=$(linode-cli linodes view "$INSTANCE_ID" --text --no-headers --format="ipv4")
echo "✅ Instance running at: $LINODE_IP"

echo ""
echo "[4/6] Waiting for SSH..."
for i in {1..30}; do
    if ssh -i "$SSH_KEY" -o StrictHostKeyChecking=no -o ConnectTimeout=3 root@$LINODE_IP "echo ok" &>/dev/null; then
        echo "✅ SSH ready"
        break
    fi
    sleep 5
done

echo ""
echo "[5/6] Installing Docker & Corto (this takes 5-8 minutes)..."

# Pass variables via SSH env vars to avoid heredoc-quoting headaches
ssh -i "$SSH_KEY" -o StrictHostKeyChecking=no root@$LINODE_IP \
    "OPENAI_API_KEY=$OPENAI_API_KEY" \
    "LINODE_IP=$LINODE_IP" \
    bash << 'REMOTE_SETUP'
set -e

# Install Docker
apt update && apt upgrade -y -qq
curl -fsSL https://get.docker.com | sh
apt install -y -qq git

# Clone the agntcy coffee repo
cd /opt
git clone https://github.com/agntcy/coffeeagntcy.git >/dev/null 2>&1
cd coffeeagntcy/coffeeAGNTCY/coffee_agents/corto

# Write .env (note: SLIM is UPPERCASE — the transport registry is case-sensitive)
cat > .env << ENVEOF
LLM_MODEL=openai/gpt-4o-mini
OPENAI_API_KEY=${OPENAI_API_KEY}
OPENAI_TEMPERATURE=0.7
DEFAULT_MESSAGE_TRANSPORT=SLIM
TRANSPORT_SERVER_ENDPOINT=http://slim:46357
CORS_ALLOWED_ORIGINS=http://localhost:3000,http://${LINODE_IP}:3000
OTLP_HTTP_ENDPOINT=http://otel-collector:4318
OPENAI_ENDPOINT=https://api.openai.com/v1
OPENAI_MODEL_NAME=gpt-4o-mini
PYTHONPATH=.
LOGGING_LEVEL=info
ENVEOF

# Patch docker-compose.yaml so the UI container has the right VITE_* env at startup.
# The default 127.0.0.1:8000 points the browser at the user's laptop, not the server.
sed -i "s|VITE_EXCHANGE_APP_API_URL=http://127.0.0.1:8000|VITE_EXCHANGE_APP_API_URL=http://${LINODE_IP}:8000|g" docker-compose.yaml

echo "--- Verifying compose patch ---"
grep VITE_EXCHANGE_APP_API_URL docker-compose.yaml
echo "-------------------------------"

# Start the stack
docker compose down 2>/dev/null || true
docker compose up -d

# CRITICAL: the pre-built ghcr.io UI image ships with a baked-in dist/ folder
# containing 127.0.0.1:8000. Vite reads env vars only at build time, so we must
# delete the cached bundle and force a fresh build inside the container.
echo "Waiting for UI container to be ready..."
for i in {1..30}; do
    if docker compose ps ui 2>/dev/null | grep -q "Up"; then
        break
    fi
    sleep 2
done

echo "Forcing UI rebuild with correct VITE_EXCHANGE_APP_API_URL..."
sleep 5
docker compose exec -T ui sh -c 'rm -rf dist && npm run build' || {
    echo "⚠️  npm rebuild failed, retrying in 10s..."
    sleep 10
    docker compose exec -T ui sh -c 'rm -rf dist && npm run build'
}

echo "Waiting 30s for everything to settle..."
sleep 30

REMOTE_SETUP

echo "✅ Corto installed and configured"

echo ""
echo "[6/6] Verifying services..."
sleep 5

UI_CHECK=$(curl -s -o /dev/null -w "%{http_code}" "http://$LINODE_IP:3000" 2>/dev/null || echo "000")
API_CHECK=$(curl -s -o /dev/null -w "%{http_code}" "http://$LINODE_IP:8000/docs" 2>/dev/null || echo "000")
PROMPTS_CHECK=$(curl -s -o /dev/null -w "%{http_code}" "http://$LINODE_IP:8000/suggested-prompts" 2>/dev/null || echo "000")
AGENT_CHECK=$(curl -s -o /dev/null -w "%{http_code}" -X POST "http://$LINODE_IP:8000/agent/prompt" \
    -H "Content-Type: application/json" \
    -d '{"prompt":"test"}' 2>/dev/null || echo "000")

echo ""
echo "🎉 =========================================="
echo "🎉 CORTO DEPLOYMENT COMPLETE"
echo "🎉 =========================================="
echo ""
echo "📋 Instance Details:"
echo "   Instance ID:   $INSTANCE_ID"
echo "   Public IP:     $LINODE_IP"
echo "   Root Password: $ROOT_PASS"
echo "   SSH Key:       $SSH_KEY"
echo ""
echo "🌐 Access URLs:"
[ "$UI_CHECK" = "200" ]      && echo "   ✅ UI:                 http://$LINODE_IP:3000" || echo "   ⏳ UI:                 http://$LINODE_IP:3000 (HTTP $UI_CHECK)"
[ "$API_CHECK" = "200" ]     && echo "   ✅ API docs:           http://$LINODE_IP:8000/docs" || echo "   ⏳ API docs:           http://$LINODE_IP:8000/docs (HTTP $API_CHECK)"
[ "$PROMPTS_CHECK" = "200" ] && echo "   ✅ Suggested prompts:  working" || echo "   ⏳ Suggested prompts:  HTTP $PROMPTS_CHECK"
[ "$AGENT_CHECK" = "200" ]   && echo "   ✅ Agent:              responding" || echo "   ⏳ Agent:              HTTP $AGENT_CHECK (farm may still be connecting; retry in 1 min)"
echo "   📊 Grafana:            http://$LINODE_IP:3001"
echo ""
echo "🔑 SSH Access:"
echo "   ssh -i $SSH_KEY root@$LINODE_IP"
echo ""
echo "📝 Test Prompt:"
echo "   curl -X POST http://$LINODE_IP:8000/agent/prompt \\"
echo "     -H 'Content-Type: application/json' \\"
echo "     -d '{\"prompt\": \"What are the flavor notes of Ethiopian coffee?\"}'"
echo ""
echo "📊 Check Logs:"
echo "   ssh -i $SSH_KEY root@$LINODE_IP"
echo "   cd /opt/coffeeagntcy/coffeeAGNTCY/coffee_agents/corto"
echo "   docker compose logs -f"
echo ""
echo "🗑️  Delete Instance (when done — STOPS BILLING):"
echo "   linode-cli linodes delete $INSTANCE_ID"
echo ""
echo "💡 First UI load: hard-refresh with Ctrl+Shift+R"
echo ""
echo "=========================================="
