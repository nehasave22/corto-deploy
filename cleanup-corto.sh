#!/bin/bash
#
# cleanup-corto.sh — Safely delete a Corto Linode instance
#
# Usage:
#   bash cleanup-corto.sh                    # interactive — lists your instances
#   bash cleanup-corto.sh <INSTANCE_ID>      # delete specific instance after confirmation

set -e

if ! command -v linode-cli &> /dev/null; then
    echo "❌ Linode CLI not found. Install with: pip install linode-cli"
    exit 1
fi

INSTANCE_ID="$1"

if [ -z "$INSTANCE_ID" ]; then
    echo "📋 Your Linode instances:"
    echo ""
    linode-cli linodes list --text --format="id,label,ipv4,status,type"
    echo ""
    read -p "Enter the Instance ID to delete (or Ctrl+C to cancel): " INSTANCE_ID
fi

if [ -z "$INSTANCE_ID" ]; then
    echo "No instance ID provided. Aborting."
    exit 1
fi

# Show what we're about to delete
echo ""
echo "Instance to delete:"
linode-cli linodes view "$INSTANCE_ID" --text --format="id,label,ipv4,type,status" 2>/dev/null || {
    echo "❌ Instance $INSTANCE_ID not found in your account."
    exit 1
}
echo ""

read -p "⚠️  Permanently delete this instance? (type 'yes' to confirm): " CONFIRM
if [ "$CONFIRM" != "yes" ]; then
    echo "Aborted."
    exit 0
fi

linode-cli linodes delete "$INSTANCE_ID"
echo "✅ Instance $INSTANCE_ID deleted. Billing stopped."
