# Corto on Linode — one-shot deploy

Spin up the [Corto](https://github.com/agntcy/coffeeagntcy) reference implementation (from the AGNTCY coffee agents project) on a fresh Linode instance with a single command.

```bash
bash deploy-corto.sh
```

In ~10-15 minutes you'll have:
- 🌐 A coffee-sommelier agent UI you can chat with
- 🔌 A REST API for programmatic access
- 📊 A Grafana dashboard with traces from the agents
- 🐳 11 Docker containers wired together via SLIM + OTel

## Quick start

```bash
# 1. Install prereqs
pip install linode-cli
linode-cli configure   # follow prompts to authenticate

# 2. Clone & run
git clone https://github.com/<YOUR-USERNAME>/corto-deploy.git
cd corto-deploy
bash deploy-corto.sh
```

You'll be prompted for your OpenAI API key (`sk-proj-...` format). The script handles everything else.

📖 **Full step-by-step:** see [DEPLOYMENT_GUIDE.md](DEPLOYMENT_GUIDE.md)

## What you need

- A [Linode](https://www.linode.com/) account (~$0.03/hr for the default plan)
- An [OpenAI API key](https://platform.openai.com/api-keys) with credit
- Bash (macOS / Linux / WSL / Git Bash)
- Python + `linode-cli`

## What's in this repo

| File | Purpose |
|---|---|
| [`deploy-corto.sh`](deploy-corto.sh) | The deploy script — creates the Linode, installs everything |
| [`cleanup-corto.sh`](cleanup-corto.sh) | Helper to safely delete an instance when you're done |
| [`DEPLOYMENT_GUIDE.md`](DEPLOYMENT_GUIDE.md) | Detailed walkthrough + troubleshooting |
| [`README.md`](README.md) | You are here |

## What the script does

1. Creates a Linode VM (Ubuntu 22.04, default `g6-standard-2` plan)
2. Installs Docker and clones the upstream [agntcy/coffeeagntcy](https://github.com/agntcy/coffeeagntcy) repo
3. Writes a working `.env` (transport set to `SLIM`, OpenAI configured)
4. Patches `docker-compose.yaml` so the UI points at the public IP (not `127.0.0.1`)
5. Brings up the stack with `docker compose up -d`
6. **Forces an in-container UI rebuild** so the JS bundle bakes with the right API URL (the pre-built ghcr.io image ships with the wrong default)
7. Verifies all four service endpoints respond and prints access URLs

## ⚠️ Costs money

Linode bills by the hour while the instance exists. The script prints the delete command when it finishes. To clean up:

```bash
bash cleanup-corto.sh <INSTANCE_ID>
# or
linode-cli linodes delete <INSTANCE_ID>
```

## Troubleshooting

See the [Troubleshooting section](DEPLOYMENT_GUIDE.md#troubleshooting) of the deployment guide. Common issues:

- **UI stuck on "Loading suggested prompts"** → hard-refresh the browser (Ctrl+Shift+R)
- **API key length warning** → your terminal duplicated the paste; retry
- **"Limit on your account"** → your Linode plan tier is restricted; try `g6-nanode-1` or open a Linode support ticket

## Contributing

PRs welcome. Particular gaps:
- macOS-tested but not yet validated on all WSL2 variants
- Could add an option for using existing SSH keys instead of generating new ones
- Could parameterize the OpenAI model (currently hardcoded to `gpt-4o-mini`)

## Credits

- [agntcy/coffeeagntcy](https://github.com/agntcy/coffeeagntcy) — the actual Corto application
- [AGNTCY](https://agntcy.org/) — the Internet of Agents project this is based on

## License

[Apache 2.0](LICENSE) — same as the upstream Corto project.
