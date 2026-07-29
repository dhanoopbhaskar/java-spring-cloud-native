#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

check_installed() {
    if command -v "$1" &>/dev/null; then
        echo -e "${GREEN}✓${NC} $1 already installed ($($2 2>&1 | head -1))"
        return 0
    fi
    return 1
}

announce() {
    echo ""
    echo "=== $1 ==="
}

# ---------------------------------------------------------------
# Docker
# ---------------------------------------------------------------
announce "Docker"
if ! check_installed docker "docker --version"; then
    echo -e "${YELLOW}Installing Docker...${NC}"
    curl -fsSL https://get.docker.com | sh
    sudo usermod -aG docker "$USER"
    echo -e "${YELLOW}Log out and back in for Docker group changes to take effect.${NC}"
fi

# ---------------------------------------------------------------
# make
# ---------------------------------------------------------------
announce "make"
if ! check_installed make "make --version"; then
    echo -e "${YELLOW}Installing make...${NC}"
    sudo apt-get update && sudo apt-get install -y build-essential
fi

# ---------------------------------------------------------------
# Java 21 (Temurin JDK)
# ---------------------------------------------------------------
announce "Java 21"
if ! java -version 2>&1 | grep -q 'version "21'; then
    if command -v java &>/dev/null; then
        echo -e "${YELLOW}Java found but not version 21. Installing JDK 21...${NC}"
    else
        echo -e "${YELLOW}Installing Java 21 (Temurin)...${NC}"
    fi
    # https://adoptium.net/installation/linux/
    sudo apt-get install -y wget apt-transport-https gpg
    wget -qO - https://packages.adoptium.net/artifactory/api/gpg/key/public | sudo gpg --dearmor -o /usr/share/keyrings/adoptium.gpg
    echo "deb [signed-by=/usr/share/keyrings/adoptium.gpg] https://packages.adoptium.net/artifactory/deb $(lsb_release -sc) main" | sudo tee /etc/apt/sources.list.d/adoptium.list
    sudo apt-get update && sudo apt-get install -y temurin-21-jdk
    echo -e "${GREEN}✓${NC} Java 21 installed"
else
    echo -e "${GREEN}✓${NC} Java 21 already installed ($(java -version 2>&1 | head -1))"
fi

# ---------------------------------------------------------------
# kind
# ---------------------------------------------------------------
announce "kind"
if ! check_installed kind "kind version"; then
    echo -e "${YELLOW}Installing kind...${NC}"
    KIND_VERSION=$(curl -sL https://api.github.com/repos/kubernetes-sigs/kind/releases/latest | grep '"tag_name"' | cut -d'"' -f4)
    curl -Lo /tmp/kind "https://kind.sigs.k8s.io/dl/${KIND_VERSION}/kind-linux-amd64"
    chmod +x /tmp/kind
    sudo mv /tmp/kind /usr/local/bin/kind
    echo -e "${GREEN}✓${NC} kind ${KIND_VERSION} installed"
fi

# ---------------------------------------------------------------
# kubectl
# ---------------------------------------------------------------
announce "kubectl"
if ! check_installed kubectl "kubectl version --client"; then
    echo -e "${YELLOW}Installing kubectl...${NC}"
    K8S_VERSION=$(curl -sL https://dl.k8s.io/release/stable.txt)
    curl -LO "https://dl.k8s.io/release/${K8S_VERSION}/bin/linux/amd64/kubectl"
    chmod +x kubectl
    sudo mv kubectl /usr/local/bin/kubectl
    echo -e "${GREEN}✓${NC} kubectl ${K8S_VERSION} installed"
fi

# ---------------------------------------------------------------
# helm
# ---------------------------------------------------------------
announce "helm"
if ! check_installed helm "helm version"; then
    echo -e "${YELLOW}Installing helm...${NC}"
    curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash
    echo -e "${GREEN}✓${NC} helm installed"
fi

# ---------------------------------------------------------------
# Summary
# ---------------------------------------------------------------
echo ""
echo "============================================="
echo "  Installation Summary"
echo "============================================="
for cmd in docker kind kubectl helm java make; do
    if command -v "$cmd" &>/dev/null; then
        echo -e "  ${GREEN}✓${NC} $cmd"
    else
        echo -e "  ${RED}✗${NC} $cmd — NOT INSTALLED"
    fi
done
echo "============================================="

echo ""
echo -e "${YELLOW}Reminder:${NC} After Docker installation, log out and back in (or run 'newgrp docker') to use Docker without sudo."
echo "Ready. Run 'make all' to spin up the full cluster."
