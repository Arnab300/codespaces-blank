#!/bin/bash
# ============================================================================
# RQ1 FULL SETUP SCRIPT — Paste into a fresh GitHub Codespace (Ubuntu 24.04)
# ============================================================================
# Prerequisites: Upload pws_attack_FINAL.zip and amf.yaml to /workspaces/codespaces-blank/
# Then run: bash setup_rq1.sh
# ============================================================================

set -e

echo "========================================="
echo "STEP 1: Install dependencies"
echo "========================================="
sudo apt update
sudo apt install -y build-essential cmake gcc g++ make git \
    python3-pip python3-setuptools python3-wheel ninja-build meson \
    libsctp-dev libgnutls28-dev libgcrypt-dev libssl-dev libidn11-dev \
    libmongoc-dev libbson-dev libyaml-dev libnghttp2-dev libmicrohttpd-dev \
    libcurl4-gnutls-dev libtins-dev libtalloc-dev flex bison \
    pkg-config lksctp-tools iproute2 gnupg curl unzip

echo "========================================="
echo "STEP 2: Install and start MongoDB"
echo "========================================="
curl -fsSL https://www.mongodb.org/static/pgp/server-6.0.asc | sudo gpg --dearmor -o /usr/share/keyrings/mongodb-server-6.0.gpg 2>/dev/null
echo "deb [ signed-by=/usr/share/keyrings/mongodb-server-6.0.gpg ] https://repo.mongodb.org/apt/ubuntu jammy/mongodb-org/6.0 multiverse" | sudo tee /etc/apt/sources.list.d/mongodb-org-6.0.list
sudo apt update
sudo apt install -y mongodb-org
sudo mkdir -p /var/lib/mongodb /var/log/mongodb
sudo chown -R mongodb:mongodb /var/lib/mongodb /var/log/mongodb 2>/dev/null || true
sudo mongod --dbpath /var/lib/mongodb --logpath /var/log/mongodb/mongod.log --fork
sleep 2
mongosh --eval "db.adminCommand('ping')" || { echo "MongoDB failed!"; exit 1; }
echo "✓ MongoDB running"

echo "========================================="
echo "STEP 3: Clone and build UERANSIM v3.2.8"
echo "========================================="
cd ~
git clone https://github.com/aligungr/UERANSIM.git
cd UERANSIM
git checkout v3.2.8

# Apply PWS attack modifications from uploaded zip
echo "Applying PWS attack modifications..."
if [ -f /workspaces/codespaces-blank/pws_attack_FINAL.zip ]; then
    unzip -o /workspaces/codespaces-blank/pws_attack_FINAL.zip
    echo "✓ Modifications applied"
else
    echo "ERROR: pws_attack_FINAL.zip not found in /workspaces/codespaces-blank/"
    echo "Upload it first, then re-run this script."
    exit 1
fi

make
echo "✓ UERANSIM built"

echo "========================================="
echo "STEP 4: Clone and build Open5GS v2.7.7"
echo "========================================="
cd ~
git clone https://github.com/open5gs/open5gs.git
cd open5gs
git checkout v2.7.7
meson build --prefix=$(pwd)/install
ninja -C build
cd build && ninja install && cd ..
echo "✓ Open5GS built"

echo "========================================="
echo "STEP 5: Configure Open5GS"
echo "========================================="

# Apply saved AMF config
if [ -f /workspaces/codespaces-blank/amf.yaml ]; then
    cp /workspaces/codespaces-blank/amf.yaml install/etc/open5gs/amf.yaml
    echo "✓ AMF config applied"
else
    echo "WARNING: amf.yaml not found, using default (may need manual fix)"
fi

# Register test subscriber
mongosh open5gs --eval '
db.subscribers.insertOne({
  "imsi": "999700000000001",
  "msisdn": [],
  "imeisv": "4370816125816151",
  "mme_host": [],
  "mme_realm": [],
  "purge_flag": [],
  "security": {
    "k": "465B5CE8B199B49FAA5F0A2EE238A6BC",
    "amf": "8000",
    "op": null,
    "opc": "E8ED289DEBA952E4283B54E88E6183CA",
    "sqn": NumberLong(513)
  },
  "ambr": {
    "downlink": {"value": 1, "unit": 3},
    "uplink": {"value": 1, "unit": 3}
  },
  "slice": [{
    "sst": 1,
    "default_indicator": true,
    "session": [{
      "name": "internet",
      "type": 3,
      "ambr": {
        "downlink": {"value": 1, "unit": 3},
        "uplink": {"value": 1, "unit": 3}
      },
      "qos": {
        "index": 9,
        "arp": {"priority_level": 8, "pre_emption_capability": 1, "pre_emption_vulnerability": 1}
      }
    }]
  }],
  "access_restriction_data": 32,
  "subscriber_status": 0,
  "network_access_mode": 0,
  "operator_determined_barring": 0,
  "__v": 0
})
'
echo "✓ Subscriber registered"

echo "========================================="
echo "STEP 6: Setup networking"
echo "========================================="
sudo ip addr add 127.0.0.4/8 dev lo 2>/dev/null || true
sudo ip addr add 127.0.0.5/8 dev lo 2>/dev/null || true
sudo ip addr add 127.0.0.7/8 dev lo 2>/dev/null || true
sudo ip addr add 127.0.0.10/8 dev lo 2>/dev/null || true
sudo ip addr add 127.0.0.11/8 dev lo 2>/dev/null || true
sudo ip addr add 127.0.0.12/8 dev lo 2>/dev/null || true
sudo ip addr add 127.0.0.13/8 dev lo 2>/dev/null || true
sudo ip addr add 127.0.0.14/8 dev lo 2>/dev/null || true
sudo ip addr add 127.0.0.15/8 dev lo 2>/dev/null || true
sudo ip addr add 127.0.0.20/8 dev lo 2>/dev/null || true
sudo ip addr add 127.0.0.200/8 dev lo 2>/dev/null || true
sudo ip tuntap add name ogstun mode tun 2>/dev/null || true
sudo ip addr add 10.45.0.1/16 dev ogstun 2>/dev/null || true
sudo ip link set ogstun up
echo "✓ Network configured"

echo "========================================="
echo "STEP 7: Start Open5GS"
echo "========================================="
cd ~/open5gs
./install/bin/open5gs-nrfd &
sleep 2
./install/bin/open5gs-scpd &
sleep 2
./install/bin/open5gs-amfd &
sleep 2
./install/bin/open5gs-smfd &
./install/bin/open5gs-ausfd &
./install/bin/open5gs-udmd &
./install/bin/open5gs-udrd &
./install/bin/open5gs-pcfd &
./install/bin/open5gs-nssfd &
./install/bin/open5gs-bsfd &
./install/bin/open5gs-upfd &
sleep 3

# Verify AMF is running
if sudo ss -lnp | grep -q 38412; then
    echo "✓ AMF is running (SCTP 38412 open)"
else
    echo "✗ AMF NOT running — check amf.yaml config"
    exit 1
fi

PROC_COUNT=$(ps aux | grep open5gs | grep -v grep | wc -l)
echo "✓ $PROC_COUNT Open5GS processes running"

echo ""
echo "========================================="
echo "SETUP COMPLETE!"
echo "========================================="
echo ""
echo "Now open 3 terminals and run:"
echo ""
echo "  Terminal 1 (gNB):"
echo "    cd ~/UERANSIM"
echo "    sudo ./build/nr-gnb -c config/open5gs-gnb.yaml 2>&1 | tee ~/gnb_pws.log"
echo ""
echo "  Terminal 2 (UE):"
echo "    cd ~/UERANSIM"
echo "    sudo ./build/nr-ue -c config/open5gs-ue-pws.yaml 2>&1 | tee ~/ue_pws.log"
echo ""
echo "  Terminal 3 (Attack trigger — wait for UE to register first):"
echo "    cd ~/UERANSIM"
echo "    ./build/nr-cli UERANSIM-gnb-999-70-1 -e \"pws-alert\""
echo ""
echo "  After triggering, save logs:"
echo "    cp ~/gnb_pws.log ~/ue_pws.log /workspaces/codespaces-blank/"
echo ""
