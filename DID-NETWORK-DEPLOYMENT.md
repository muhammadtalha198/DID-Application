## DID Network Deployment Guide (Docker Compose + Ansible)

This document is your **step‑by‑step playbook** to deploy your DID platform on Hyperledger Fabric in two modes:

- **Mode 1 — Single server (now)**:  
  1 orderer + 2 peers + 1 org (Org1) on **one machine**.
- **Mode 2 — HA Raft cluster (later)**:  
  3 Raft orderers + 2 Org1 peers on multiple machines.

You will:

- Use **Docker Compose** for the core Fabric containers.
- Use **Ansible** to install prerequisites and run the right compose file on your servers.
- Have **clear switches** so you know exactly *what to change, where* when you scale from Mode 1 → Mode 2.

---

### 0. Folder layout we are adding

We will create this structure under `fabric-samples`:

```text
fabric-samples/
  DID-NETWORK-DEPLOYMENT.md         ← this guide
  deploy-did-network/
    docker-compose.single-node.yml  ← 1 orderer + 2 peers (one server)
    docker-compose.raft-ha.yml      ← 3 orderers + 2 peers (multi‑server)
    ansible/
      inventory/
        hosts.ini                   ← your servers (single or multi)
      group_vars/
        all.yml                     ← global vars: mode, counts, paths
      deploy_single_node.yml        ← Ansible playbook: single‑node
      deploy_ha.yml                 ← Ansible playbook: HA Raft
```

You only need to edit:

- `deploy-did-network/ansible/inventory/hosts.ini`
- `deploy-did-network/ansible/group_vars/all.yml`

Everything else stays the same when you scale up.

---

### 1. Prerequisites (do these once on every server)

On **each** server that will run Fabric containers:

- **OS**: Linux (Ubuntu 20.04+ recommended; macOS is ok for dev only).
- **Install Docker** (20.x+).
- **Install docker‑compose** (v2+).
- **Install Ansible** on your **control machine** (can be your laptop or one of the servers).

```bash
docker version
docker compose version   # or: docker-compose --version
ansible --version
```

> You will run Ansible playbooks **from your laptop** (or any control host) that can SSH into your servers.

Basic checks:

---

### 2. Crypto material (MSP and TLS) – high‑level

Both Compose files assume you already have **MSP + TLS material** generated for:

- `OrdererOrg`:
  - `orderer.example.com` (single‑node mode)
  - `orderer1.example.com`, `orderer2.example.com`, `orderer3.example.com` (HA mode)
- `Org1`:
  - `peer0.org1.example.com`
  - `peer1.org1.example.com`
- CA servers for `OrdererOrg` and `Org1`.

You can generate this in two ways:

- **Option A (recommended for prod)**: use **Fabric CA** to register/enroll orderers, peers, admins, and app users.
- **Option B (faster for dev)**: use `cryptogen` to generate MSPs once, then copy to your servers.

For now, keep using how you generate crypto today. Just make sure that on the **target server(s)** you end up with a directory tree like:

```text
/opt/fabric/crypto-config/
  ordererOrganizations/example.com/...
  peerOrganizations/org1.example.com/...
```

You will reference this base path via a variable in `group_vars/all.yml`.

---

### 3. Configuration variables (WHERE you change topology)

Open `deploy-did-network/ansible/group_vars/all.yml`. It will contain variables like:

```yaml
# Topology mode: "single" or "ha"
fabric_topology_mode: "single"

# Base path on target servers where MSP/TLS material lives
fabric_crypto_base: "/opt/fabric/crypto-config"

# Docker project/network name
fabric_project_name: "didnetwork"

# Channel and chaincode names
fabric_channel_name: "didchannel"
fabric_chaincode_name: "basic"
fabric_contract_name: "DIDContract"

# Paths for your blockchain-service app identity (on servers)
app_tls_cert_path: "/opt/fabric/app-identities/tls/peer-ca.pem"
app_cert_path: "/opt/fabric/app-identities/appUser/signcert.pem"
app_key_path: "/opt/fabric/app-identities/appUser/priv_sk"
```

#### To stay in **single‑node** mode (now)

- Ensure:

```yaml
fabric_topology_mode: "single"
```

- Run:

```bash
cd fabric-samples/deploy-did-network/ansible
ansible-playbook -i inventory/hosts.ini deploy_single_node.yml
```

#### To switch to **HA mode** later (3 orderers)

When you have more servers:

- Change:

```yaml
fabric_topology_mode: "ha"
```

- Update `inventory/hosts.ini` to list multiple orderer hosts and peer hosts.
- Run:

```bash
cd fabric-samples/deploy-did-network/ansible
ansible-playbook -i inventory/hosts.ini deploy_ha.yml
```

That’s the only switch you really need to remember: **topology mode + inventory**.

---

### 4. Ansible inventory – WHERE you define servers

Open `deploy-did-network/ansible/inventory/hosts.ini`.

#### 4.1 Single‑node example (your current case)

```ini
[all:vars]
ansible_user=ubuntu          # SSH user
ansible_ssh_private_key_file=~/.ssh/id_rsa

[orderers]
single-node ansible_host=YOUR_SERVER_IP_OR_DNS

[peers]
single-node ansible_host=YOUR_SERVER_IP_OR_DNS

[cas]
single-node ansible_host=YOUR_SERVER_IP_OR_DNS
```

All groups point to the same machine.

#### 4.2 HA example (later)

```ini
[all:vars]
ansible_user=ubuntu
ansible_ssh_private_key_file=~/.ssh/id_rsa

[orderers]
orderer1 ansible_host=ORDERER1_IP
orderer2 ansible_host=ORDERER2_IP
orderer3 ansible_host=ORDERER3_IP

[peers]
peer0 ansible_host=PEER0_IP
peer1 ansible_host=PEER1_IP

[cas]
ca1 ansible_host=CA1_IP
ca2 ansible_host=CA2_IP
```

You will only edit this file when adding/removing nodes.

---

### 5. Docker Compose – single‑node stack + API container

File: `deploy-did-network/docker-compose.single-node.yml`

This compose file defines:

- `orderer.example.com`       – single orderer (Solo/Raft with one node, dev‑grade).
- `peer0.org1.example.com`   – first Org1 peer.
- `peer1.org1.example.com`   – second Org1 peer.
- `couchdb0`, `couchdb1`     – CouchDB for each peer (optional, but recommended).
- `ca_org1`, `ca_orderer`    – Fabric CA servers (can be disabled if you pre‑generated crypto).
- `blockchain-api`           – your Go REST API running as a container, talking to `peer0`.

Key ideas:

- All services join a common Docker network: `didnetwork_net`.
- MSP/TLS directories are mounted from the host (`fabric_crypto_base`) into containers.
- Ports are **not** bound to `localhost` in production; they bind to `0.0.0.0` for server access, but you still firewall them.

You don’t need to memorize the YAML; you just:

1. Generate/copy your crypto into `fabric_crypto_base` on the server.
2. Run the Ansible playbook; it will:
   - copy `docker-compose.single-node.yml` to `/opt/fabric/deploy/`
   - run `docker compose -f docker-compose.single-node.yml up -d`

If you ever need to inspect or tweak the services, you open:

- `deploy-did-network/docker-compose.single-node.yml`

Only edit it if you want to:

- change ports,
- change image tags,
- or add/remove services like monitoring.

For the **API container** specifically:

- It is defined as the `blockchain-api` service.
- It builds from your Go code in `blockchain-service/` using the `Dockerfile` there.
- It uses these environment variables (set directly in the compose file):
  - `FABRIC_MSP_ID=Org1MSP`
  - `FABRIC_CHANNEL_NAME=didchannel`
  - `FABRIC_CHAINCODE_NAME=basic`
  - `FABRIC_CONTRACT_NAME=DIDContract`
  - `FABRIC_PEER_ENDPOINT=dns:///peer0.org1.example.com:7051`
  - `FABRIC_PEER_HOST_OVERRIDE=peer0.org1.example.com`
  - `FABRIC_TLS_CERT_PATH=/app/crypto/peers/peer0.org1.example.com/tls/ca.crt`
  - `FABRIC_CERT_PATH=/app/crypto/users/Admin@org1.example.com/msp/signcerts`
  - `FABRIC_KEY_PATH=/app/crypto/users/Admin@org1.example.com/msp/keystore`
  - `SERVER_PORT=8080`

And it mounts the Org1 MSP/TLS tree from the server into the container at `/app/crypto`, so the paths above line up with the actual files generated by `cryptogen`.

---

### 6. Docker Compose – HA Raft stack (3 orderers)

File: `deploy-did-network/docker-compose.raft-ha.yml`

This is similar to the single‑node file but adds:

- `orderer1.example.com`
- `orderer2.example.com`
- `orderer3.example.com`

Each orderer mounts:

- its own MSP + TLS directories under `ordererOrganizations/example.com/orderers/ordererN.example.com/`
- the **same genesis block** (for the Raft cluster).

You will:

1. Generate Raft crypto + genesis (with `configtxgen` and your `configtx.yaml`).
2. Copy the crypto tree to each orderer machine under `fabric_crypto_base`.
3. Use `deploy_ha.yml` to run this compose file on the right hosts.

Again, you don’t have to write this YAML yourself – it will live in:

- `deploy-did-network/docker-compose.raft-ha.yml`

You only edit it if you want to change image tags, ports, or add new services.

---

### 7. Ansible playbooks – how deployment is automated

You will have two main playbooks:

- `deploy-did-network/ansible/deploy_single_node.yml`
- `deploy-did-network/ansible/deploy_ha.yml`

They both do the same **high‑level** things:

1. Install Docker + docker‑compose (if not installed).
2. Create `/opt/fabric/deploy/` on the target hosts.
3. Copy the appropriate compose file (single or ha) to that directory.
4. Run `docker compose up -d`.

So if you’re asking “**where do I change node counts?**”:

- **Not** in these playbooks.
- You change **which compose file** they use (already hardcoded per playbook) and **which hosts** are in `hosts.ini`.

If in the future you add more peers, you:

1. Add new peer definitions to `docker-compose.raft-ha.yml`.
2. Add their servers to `inventory/hosts.ini` under `[peers]`.
3. Re-run `deploy_ha.yml`.

---

### 8. Connecting `blockchain-service` to this production network

Your Go API already supports env vars in `config/config.go`:

- `FABRIC_MSP_ID`
- `FABRIC_CHANNEL_NAME`
- `FABRIC_CHAINCODE_NAME`
- `FABRIC_CONTRACT_NAME`
- `FABRIC_PEER_ENDPOINT`
- `FABRIC_PEER_HOST_OVERRIDE`
- `FABRIC_TLS_CERT_PATH`
- `FABRIC_CERT_PATH`
- `FABRIC_KEY_PATH`
- `SERVER_PORT`

On your **API server** (could be one of the Fabric servers or a separate one), you will:

1. Copy the **app identity** MSP/TLS files (enrolled from CA) to:

   - `app_tls_cert_path`
   - `app_cert_path`
   - `app_key_path`

2. Export env vars (or put them in a systemd unit / docker‑compose):

```bash
export FABRIC_MSP_ID=Org1MSP
export FABRIC_CHANNEL_NAME=didchannel
export FABRIC_CHAINCODE_NAME=basic
export FABRIC_CONTRACT_NAME=DIDContract

# Point to a reachable Org1 peer
export FABRIC_PEER_ENDPOINT=dns:///peer0.org1.example.com:7051
export FABRIC_PEER_HOST_OVERRIDE=peer0.org1.example.com

export FABRIC_TLS_CERT_PATH=/opt/fabric/app-identities/tls/peer-ca.pem
export FABRIC_CERT_PATH=/opt/fabric/app-identities/appUser/signcert.pem
export FABRIC_KEY_PATH=/opt/fabric/app-identities/appUser/priv_sk

export SERVER_PORT=8080
```

3. Run your service (example):

```bash
cd fabric-samples/blockchain-service
go run cmd/server/main.go
```

> If you containerize `blockchain-service`, you will mount these paths from a Docker volume or Kubernetes secret and set the env vars in the container spec.

---

### 9. What you should remember for future changes

When you need to **add more nodes** or **change topology**, you will:

- **Edit `inventory/hosts.ini`** – add/remove servers under `[orderers]`, `[peers]`, `[cas]`.
- **Edit `docker-compose.raft-ha.yml`** – add new services for each new orderer/peer.
- **(Optional) Edit `group_vars/all.yml`** – adjust `fabric_topology_mode`, base paths, etc.

You will **not** need to modify your chaincode (`didinfo.go`) or your API (`blockchain-service`) for topology changes, as long as:

- Channel name stays `didchannel`.
- Chaincode name stays `basic`.
- Contract name stays `DIDContract`.

---

### 10. Next step for you

1. Open `deploy-did-network/ansible/inventory/hosts.ini` and put in your **current server IP**.
2. Open `deploy-did-network/ansible/group_vars/all.yml` and set:
   - `fabric_topology_mode: "single"`
   - `fabric_crypto_base` to where you will store MSP/TLS on that server.
3. Generate/copy your crypto to that path on the server.
4. Run:

```bash
cd fabric-samples/deploy-did-network/ansible
ansible-playbook -i inventory/hosts.ini deploy_single_node.yml
```

Once your server is up with orderer + 2 peers, you can:

- Create `didchannel`.
- Deploy your `basic` (`DIDContract`) chaincode.
- Point `blockchain-service` to `peer0.org1.example.com` using the env vars above.

Later, when you add more machines, we will switch to `deploy_ha.yml` and update `docker-compose.raft-ha.yml` and `hosts.ini` together.

