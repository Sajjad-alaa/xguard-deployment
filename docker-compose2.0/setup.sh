#!/usr/bin/env bash
# shellcheck shell=bash
# The colour palette is not fully used, and the SCRIPT_DIR fallback to pwd is intended.
# shellcheck disable=SC2034,SC2015
set -euo pipefail

# XGuard setup script
# Usage: bash <(curl -sSL https://raw.githubusercontent.com/Sajjad-alaa/xguard-deployment/HEAD/docker-compose2.0/setup.sh)
#
# Options:
#   --tag TAG         image tag for Core, Edge and Gateway (default: 2, the newest 2.x release)
#   --no-masquerade   disable IP masquerade on the gateway
#   --help            show this help and exit
#
# It writes .env with generated secrets (database password, Edge and Gateway adoption tokens,
# setup code), starts the stack with docker-compose.yaml and prints the setup code.

COMPOSE_FILE_URL="https://raw.githubusercontent.com/Sajjad-alaa/xguard-deployment/HEAD/docker-compose2.0/docker-compose.yaml"
COMPOSE_FILE="./docker-compose.yaml"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd || pwd)"
COMPOSE_FILE_LOCAL="${SCRIPT_DIR}/docker-compose.yaml"

VERSION="2.0.0"

XGUARD_CORE_TAG="2"
XGUARD_PROXY_TAG="2"
XGUARD_GATEWAY_TAG="2"

check_character_support() {
  echo -e "$1" | grep -q "$1"
}

init_term() {
  if check_character_support "√"; then
    TXT_CHECK="✓"
    TXT_BEGIN="▶"
    TXT_SUB="▷"
    TXT_X="✗"
  else
    TXT_CHECK="+"
    TXT_BEGIN=">>"
    TXT_SUB=">"
    TXT_X="x"
  fi

  if [[ $TERM == *"256"* ]]; then
    C_RED="\033[31m"
    C_GREEN="\033[32m"
    C_YELLOW="\033[33m"
    C_LRED="\033[91m"
    C_LGREEN="\033[92m"
    C_LYELLOW="\033[93m"
    C_LBLUE="\033[94m"
    C_BOLD="\033[1m"
    C_BG_GREY="\033[100m"
    C_END="\033[0m"
  else
    C_RED=""
    C_GREEN=""
    C_YELLOW=""
    C_LRED=""
    C_LGREEN=""
    C_LYELLOW=""
    C_LBLUE=""
    C_BOLD=""
    C_BG_GREY=""
    C_END=""
  fi
}

info()    { echo -e " ${TXT_BEGIN} $*"; }
success() { echo -e " ${C_LGREEN}${TXT_CHECK}${C_END} $*"; }
warn()    { echo -e " ${C_LYELLOW}${TXT_X}${C_END} $*"; }
error()   { echo -e " ${C_LRED}${TXT_X}${C_END} $*" >&2; }
die()     { error "$*"; exit 1; }
section() { echo -e "\n${C_BOLD}$*${C_END}\n"; }

print_header() {
  echo -e "${C_LBLUE}"
  cat << 'LOGO'
           #
      ##   #
    ##  ## #        #              ##                                        #
  ##      ##        #             #         #                                #
  #   ##   #   #### #    ####   #####   ####    #     #    ####    ###  #### #
  # ##  ##    #    ##   #    ##   #    #    #   #     #   #    #  #    #    ##
  ##      ##  #     #  ########   #    #    #   #     #        #  #    #     #
  # ##  ## #  #     #  ##         #    #####    #     #   ######  #    #     #
  #   ##   #  #    ##   #     #   #    #        #     #  #     #  #    #    ##
  ##      ##   #### #    #####    #    #######   #### #   #### #  #     #### #
    ##  ## #                          #       #
      ##   #                           #######
          #
LOGO
  echo -e "${C_END}"
  echo "XGuard docker compose setup script"
  echo "Version: ${VERSION}"
  echo -e "XGuard is a fork of Defguard (copyright ©2023-2026 ${C_BOLD}defguard sp. z o.o.${C_END}), AGPL-3.0"
  echo
}

usage() {
  echo "Usage: $(basename "$0") [OPTIONS]"
  echo
  echo "Available options:"
  echo "  --tag TAG         image tag for Core, Edge and Gateway (default: 2; for example 2.2.0)"
  echo "  --no-masquerade   disable IP masquerade on the gateway"
  echo "  --version         show version and exit"
  echo "  --help            show this help and exit"
  echo
  exit 0
}

parse_args() {
    # Since the Gateway is running entirely in the Container,
    # the masquerade is added by default to ensure it can access the host network.
  MASQUERADE=true
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --no-masquerade)
        MASQUERADE=false
        shift ;;
      --tag)
        [[ $# -ge 2 && -n "$2" ]] || die "--tag needs a value, for example --tag 2.2.0"
        [[ "$2" =~ ^[A-Za-z0-9._-]+$ ]] || die "Invalid tag: $2"
        XGUARD_CORE_TAG="$2"
        XGUARD_PROXY_TAG="$2"
        XGUARD_GATEWAY_TAG="$2"
        shift 2 ;;
      --version)
        echo "$(basename "$0") version $VERSION"
        exit 0 ;;
      --help|-h)
        usage ;;
      *)
        die "Unknown option: $1. Run with --help for usage." ;;
    esac
  done
}

gen_secret() {
  if command -v openssl &>/dev/null; then
    openssl rand -hex 32
  else
    tr -dc 'a-f0-9' </dev/urandom 2>/dev/null | head -c 64 || true
  fi
}

get_host_ip() {
  local ip=""
  if command -v ip &>/dev/null; then
    ip=$(ip route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src") print $(i+1); exit}')
  fi
  if [[ -z "$ip" ]] && command -v ipconfig &>/dev/null; then
    ip=$(ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1 2>/dev/null || true)
  fi
  if [[ -z "$ip" ]]; then
    ip=$(hostname -I 2>/dev/null | awk '{print $1}')
  fi
  printf '%s' "${ip:-127.0.0.1}"
}

check_deps() {
  section "Checking dependencies"

  if ! command -v docker &>/dev/null; then
    die "Docker is not installed. Please install it first: https://docs.docker.com/get-docker/"
  fi
  success "Docker found: $(docker --version)"

  if ! docker compose version &>/dev/null 2>&1; then
    die "Docker Compose plugin is not installed. Please install it: https://docs.docker.com/compose/install/"
  fi
  success "Docker Compose found: $(docker compose version --short)"

  if ! command -v curl &>/dev/null && ! command -v wget &>/dev/null; then
    die "Neither curl nor wget is available. Please install one of them."
  fi
}

check_volumes() {
  # The compose project is called "xguard", so its database volume is "xguard_db".
  if docker volume inspect xguard_db &>/dev/null; then
    die "Docker volume xguard_db already exists (an existing installation). Start it with 'docker compose up -d', or remove it with 'docker compose down -v' (deletes all data) before running setup."
  fi
}

download_compose_file() {
  section "Preparing compose file"

  if [[ -f "$COMPOSE_FILE" ]]; then
    success "Found existing ${COMPOSE_FILE} – skipping download."
    return
  fi

  if [[ -f "$COMPOSE_FILE_LOCAL" ]]; then
    cp "$COMPOSE_FILE_LOCAL" "$COMPOSE_FILE"
    success "Loaded compose file from local path."
    return
  fi

  info "Downloading docker-compose.yaml..."
  if command -v curl &>/dev/null; then
    curl -sSfL "$COMPOSE_FILE_URL" -o "$COMPOSE_FILE"
  else
    wget -qO "$COMPOSE_FILE" "$COMPOSE_FILE_URL"
  fi
  success "Compose file downloaded."
}

journald_available() {
  # Docker Desktop runs the daemon in a VM with no journal, even when the host has one.
  [[ "$(docker info --format '{{.OperatingSystem}}' 2>/dev/null)" != *"Docker Desktop"* ]] \
    && [[ -S /run/systemd/journal/socket ]]
}

configure_logging() {
  if ! grep -q '#journald ' "$COMPOSE_FILE"; then
    return
  fi

  if ! journald_available; then
    warn "journald not available – using Docker's default log driver."
    return
  fi

  local tmp
  tmp=$(mktemp)
  sed 's/^\([[:space:]]*\)#journald /\1/' "$COMPOSE_FILE" > "$tmp"
  mv "$tmp" "$COMPOSE_FILE"
  success "journald found – container logs go to the system journal."
}

gen_setup_code() {
  # 20 characters from an alphabet without look-alikes, grouped in fours like Core's own codes.
  local alphabet="ABCDEFGHJKMNPQRSTVWXYZ23456789" code="" byte i
  for i in $(seq 1 20); do
    byte=$(od -An -N1 -tu1 /dev/urandom | tr -d ' ')
    # 30 symbols: reject 240-255 so that every symbol is equally likely.
    while (( byte >= 240 )); do byte=$(od -An -N1 -tu1 /dev/urandom | tr -d ' '); done
    code+="${alphabet:byte % 30:1}"
    if (( i % 4 == 0 && i < 20 )); then code+="-"; fi
  done
  printf '%s' "$code"
}

write_env() {
  section "Generating configuration"

  if [[ -f ".env" ]]; then
    warn ".env already exists – skipping generation. Remove it to regenerate."
    SETUP_CODE=$(sed -n 's/^XGUARD_SETUP_TOKEN=//p' .env | head -n 1)
    return
  fi

  local db_password edge_token gateway_token
  db_password=$(gen_secret | head -c 32)
  edge_token=$(gen_secret)
  gateway_token=$(gen_secret)
  [[ ${#db_password} -eq 32 && ${#edge_token} -eq 64 && ${#gateway_token} -eq 64 ]] \
    || die "Could not generate random secrets (needs openssl or /dev/urandom)."
  SETUP_CODE=$(gen_setup_code)

  info "Image tags: core ${XGUARD_CORE_TAG}, edge ${XGUARD_PROXY_TAG}, gateway ${XGUARD_GATEWAY_TAG}"

  (
    umask 077
    cat > .env << ENVEOF
# XGuard – generated by setup.sh on $(date -u +"%Y-%m-%dT%H:%M:%SZ")
# All settings: docker-compose2.0/.env.example in Sajjad-alaa/xguard-deployment.

XGUARD_CORE_TAG=${XGUARD_CORE_TAG}
XGUARD_PROXY_TAG=${XGUARD_PROXY_TAG}
XGUARD_GATEWAY_TAG=${XGUARD_GATEWAY_TAG}

XGUARD_DB_NAME=xguard
XGUARD_DB_USER=xguard
XGUARD_DB_PASSWORD=${db_password}

# Core adopts Edge and Gateway with these tokens at its first start.
XGUARD_EDGE_ADOPTION_TOKEN=${edge_token}
XGUARD_GATEWAY_ADOPTION_TOKEN=${gateway_token}

# Setup code for the first admin (valid only until the first admin exists).
XGUARD_SETUP_TOKEN=${SETUP_CODE}

# The wizard is reached over plain HTTP. Set false once HTTPS is in front of Core.
XGUARD_COOKIE_INSECURE=true

XGUARD_MASQUERADE=${MASQUERADE}
ENVEOF
  )

  success ".env written (mode 600)"
}

launch() {
  section "Starting XGuard"

  info "Pulling images (this may take a moment)..."
  docker compose -f "$COMPOSE_FILE" pull

  info "Starting services..."
  docker compose -f "$COMPOSE_FILE" up -d

  success "All services started."
}

show_wizard_info() {
  local wizard_url
  wizard_url="http://$(get_host_ip):8000"

  echo
  echo -e " ${TXT_BEGIN} Services status:"
  echo
  docker compose -f "$COMPOSE_FILE" ps
  echo
  echo -e "${C_LGREEN}${C_BOLD} ${TXT_CHECK} All containers are up. ${C_END}"
  echo
  echo -e "${C_LGREEN}${C_BOLD}  ╔══════════════════════════════════════════════════════╗"
  echo -e "  ║                                                      ║"
  echo -e "  ║   Continue setup in your browser:                    ║"
  printf  "  ║   %-51s║\n" "${wizard_url}"
  echo -e "  ║                                                      ║"
  printf  "  ║   Setup code: %-39s║\n" "${SETUP_CODE:-in .env (XGUARD_SETUP_TOKEN)}"
  echo -e "  ║                                                      ║"
  echo -e "  ╚══════════════════════════════════════════════════════╝${C_END}"
  echo
}

SETUP_CODE=""

main() {
  init_term
  parse_args "$@"
  print_header
  check_deps
  check_volumes
  download_compose_file
  configure_logging
  write_env
  launch
  show_wizard_info
}

main "$@"
