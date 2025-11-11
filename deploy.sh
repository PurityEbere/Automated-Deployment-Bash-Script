#!/bin/bash

set -euo pipefail  # Exit on error, undefined vars, pipe failures

# GLOBAL VARIABLES


SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOG_FILE="${SCRIPT_DIR}/deploy_$(date +%Y%m%d_%H%M%S).log"
CLEANUP_MODE=false
TEMP_DIR=""

#adding a cColor codes for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' 

## LOGGING FUNCTIONS

log() {
    local level="$1"
    shift
    local message="$*"
    local timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    echo "[${timestamp}] [${level}] ${message}" | tee -a "${LOG_FILE}"
}

log_info() {
    echo -e "${BLUE}[INFO]${NC} $*" | tee -a "${LOG_FILE}"
}

log_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $*" | tee -a "${LOG_FILE}"
}

log_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $*" | tee -a "${LOG_FILE}"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $*" | tee -a "${LOG_FILE}"
}

# ERROR HANDLING

cleanup() {
    if [[ -n "${TEMP_DIR}" && -d "${TEMP_DIR}" ]]; then
        log_info "Cleaning up temporary directory: ${TEMP_DIR}"
        rm -rf "${TEMP_DIR}"
    fi
}

error_exit() {
    log_error "$1"
    cleanup
    exit "${2:-1}"
}

trap cleanup EXIT
trap 'error_exit "Script interrupted" 130' INT TERM

# INPUT VALIDATION FUNCTIONS

validate_url() {
    local url="$1"
    if [[ ! "$url" =~ ^https?:// ]]; then
        return 1
    fi
    return 0
}

validate_ip() {
    local ip="$1"
    if [[ "$ip" =~ ^[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}$ ]]; then
        return 0
    fi
    return 1
}

validate_port() {
    local port="$1"
    if [[ "$port" =~ ^[0-9]+$ ]] && [ "$port" -ge 1 ] && [ "$port" -le 65535 ]; then
        return 0
    fi
    return 1
}

validate_file_exists() {
    local file="$1"
    if [[ -f "$file" ]]; then
        return 0
    fi
    return 1
}

# USER INPUT COLLECTION

collect_user_input() {
    log_info "=== Collecting Deployment Parameters ==="
    
    # Git Repository URL
    while true; do
        read -p "Enter Git Repository URL: " GIT_REPO_URL
        if validate_url "$GIT_REPO_URL"; then
            break
        else
            log_error "Invalid URL format. Please enter a valid HTTP/HTTPS URL."
        fi
    done
    
    # Personal Access Token
    read -sp "Enter Personal Access Token (PAT): " GIT_PAT
    echo
    if [[ -z "$GIT_PAT" ]]; then
        error_exit "PAT cannot be empty" 1
    fi
    
    # Branch name
    read -p "Enter branch name (default: main): " BRANCH_NAME
    BRANCH_NAME=${BRANCH_NAME:-main}
    
    # SSH Username
    read -p "Enter remote server SSH username: " SSH_USER
    if [[ -z "$SSH_USER" ]]; then
        error_exit "SSH username cannot be empty" 1
    fi
    
    # Server IP
    while true; do
        read -p "Enter remote server IP address: " SERVER_IP
        if validate_ip "$SERVER_IP"; then
            break
        else
            log_error "Invalid IP address format."
        fi
    done
    
    # SSH Key Path
    while true; do
        read -p "Enter SSH key path (default: ~/.ssh/id_rsa): " SSH_KEY_PATH
        SSH_KEY_PATH=${SSH_KEY_PATH:-~/.ssh/id_rsa}
        SSH_KEY_PATH="${SSH_KEY_PATH/#\~/$HOME}"
        if validate_file_exists "$SSH_KEY_PATH"; then
            break
        else
            log_error "SSH key file not found: $SSH_KEY_PATH"
        fi
    done
    
    # Application Port
    while true; do
        read -p "Enter application internal port: " APP_PORT
        if validate_port "$APP_PORT"; then
            break
        else
            log_error "Invalid port number (1-65535)."
        fi
    done
    
    # Project name (extracted from repo URL)
    PROJECT_NAME=$(basename "$GIT_REPO_URL" .git)
    
    log_success "All parameters collected successfully"
}

# REPOSITORY OPERATIONS

clone_or_update_repository() {
    log_info "=== Step 2: Cloning/Updating Repository ==="
    
    TEMP_DIR="${SCRIPT_DIR}/${PROJECT_NAME}_temp"
    
    # Prepare authenticated URL
    local auth_url=$(echo "$GIT_REPO_URL" | sed "s|https://|https://${GIT_PAT}@|")
    
    if [[ -d "$TEMP_DIR" ]]; then
        log_info "Repository already exists. Pulling latest changes..."
        cd "$TEMP_DIR" || error_exit "Failed to navigate to repository" 2
        
        git fetch origin || error_exit "Failed to fetch from origin" 2
        git checkout "$BRANCH_NAME" || error_exit "Failed to checkout branch: $BRANCH_NAME" 2
        git pull origin "$BRANCH_NAME" || error_exit "Failed to pull latest changes" 2
        
        log_success "Repository updated successfully"
    else
        log_info "Cloning repository..."
        git clone -b "$BRANCH_NAME" "$auth_url" "$TEMP_DIR" || error_exit "Failed to clone repository" 2
        
        log_success "Repository cloned successfully"
    fi
    
    cd "$TEMP_DIR" || error_exit "Failed to navigate to cloned directory" 2
}

# DOCKERFILE VERIFICATION

verify_docker_files() {
    log_info "=== Step 3: Verifying Docker Configuration ==="
    
    if [[ -f "Dockerfile" ]]; then
        log_success "Dockerfile found"
        DOCKER_MODE="dockerfile"
    elif [[ -f "docker-compose.yml" ]] || [[ -f "docker-compose.yaml" ]]; then
        log_success "docker-compose.yml found"
        DOCKER_MODE="compose"
    else
        error_exit "Neither Dockerfile nor docker-compose.yml found in repository" 3
    fi
}

# SSH CONNECTIVITY CHECK

test_ssh_connection() {
    log_info "=== Step 4: Testing SSH Connection ==="
    
    if ssh -o BatchMode=yes -o ConnectTimeout=10 -i "$SSH_KEY_PATH" "${SSH_USER}@${SERVER_IP}" "echo 'SSH connection successful'" &>/dev/null; then
        log_success "SSH connection verified"
    else
        error_exit "Failed to establish SSH connection to ${SSH_USER}@${SERVER_IP}" 4
    fi
}

# REMOTE ENVIRONMENT SETUP

setup_remote_environment() {
    log_info "=== Step 5: Preparing Remote Environment ==="
    
    ssh -i "$SSH_KEY_PATH" "${SSH_USER}@${SERVER_IP}" bash <<'ENDSSH'
        set -e
        
        echo "[INFO] Updating system packages..."
        sudo apt-get update -qq
        
        echo "[INFO] Installing Docker..."
        if ! command -v docker &> /dev/null; then
            sudo apt-get install -y apt-transport-https ca-certificates curl software-properties-common
            curl -fsSL https://download.docker.com/linux/ubuntu/gpg | sudo apt-key add -
            sudo add-apt-repository "deb [arch=amd64] https://download.docker.com/linux/ubuntu $(lsb_release -cs) stable"
            sudo apt-get update -qq
            sudo apt-get install -y docker-ce docker-ce-cli containerd.io
            echo "[SUCCESS] Docker installed"
        else
            echo "[INFO] Docker already installed"
        fi
        
        echo "[INFO] Installing Docker Compose..."
        if ! command -v docker-compose &> /dev/null; then
            sudo curl -L "https://github.com/docker/compose/releases/latest/download/docker-compose-$(uname -s)-$(uname -m)" -o /usr/local/bin/docker-compose
            sudo chmod +x /usr/local/bin/docker-compose
            echo "[SUCCESS] Docker Compose installed"
        else
            echo "[INFO] Docker Compose already installed"
        fi
        
        echo "[INFO] Installing Nginx..."
        if ! command -v nginx &> /dev/null; then
            sudo apt-get install -y nginx
            echo "[SUCCESS] Nginx installed"
        else
            echo "[INFO] Nginx already installed"
        fi
        
        echo "[INFO] Adding user to docker group..."
        sudo usermod -aG docker $USER || true
        
        echo "[INFO] Starting services..."
        sudo systemctl enable docker
        sudo systemctl start docker
        sudo systemctl enable nginx
        sudo systemctl start nginx
        
        echo "[INFO] Verifying installations..."
        docker --version
        docker-compose --version
        nginx -v
        
        echo "[SUCCESS] Remote environment prepared"
ENDSSH
    
    if [[ $? -eq 0 ]]; then
        log_success "Remote environment setup completed"
    else
        error_exit "Failed to setup remote environment" 5
    fi
}

# FILE TRANSFER

transfer_files() {
    log_info "=== Step 6: Transferring Project Files ==="
    
    local remote_path="/home/${SSH_USER}/${PROJECT_NAME}"
    
    # Create remote directory
    ssh -i "$SSH_KEY_PATH" "${SSH_USER}@${SERVER_IP}" "mkdir -p ${remote_path}"
    
    # Transfer files using rsync
    log_info "Syncing files to remote server..."
    rsync -avz --delete -e "ssh -i ${SSH_KEY_PATH}" \
        --exclude '.git' \
        --exclude '*.log' \
        --exclude 'node_modules' \
        "${TEMP_DIR}/" "${SSH_USER}@${SERVER_IP}:${remote_path}/"
    
    if [[ $? -eq 0 ]]; then
        log_success "Files transferred successfully"
    else
        error_exit "Failed to transfer files" 6
    fi
}

# DOCKER DEPLOYMENT

deploy_docker_application() {
    log_info "=== Step 7: Deploying Dockerized Application ==="
    
    local remote_path="/home/${SSH_USER}/${PROJECT_NAME}"
    
    ssh -i "$SSH_KEY_PATH" "${SSH_USER}@${SERVER_IP}" bash <<ENDSSH
        set -e
        cd ${remote_path}
        
        echo "[INFO] Stopping existing containers..."
        docker stop ${PROJECT_NAME} 2>/dev/null || true
        docker rm ${PROJECT_NAME} 2>/dev/null || true
        
        if [[ "$DOCKER_MODE" == "dockerfile" ]]; then
            echo "[INFO] Building Docker image..."
            docker build -t ${PROJECT_NAME}:latest .
            
            echo "[INFO] Running Docker container..."
            docker run -d \
                --name ${PROJECT_NAME} \
                --restart unless-stopped \
                -p ${APP_PORT}:${APP_PORT} \
                ${PROJECT_NAME}:latest
        else
            echo "[INFO] Stopping docker-compose services..."
            docker-compose down || true
            
            echo "[INFO] Starting docker-compose services..."
            docker-compose up -d --build
        fi
        
        echo "[INFO] Waiting for container to be healthy..."
        sleep 5
        
        echo "[INFO] Checking container status..."
        if [[ "$DOCKER_MODE" == "dockerfile" ]]; then
            docker ps | grep ${PROJECT_NAME}
        else
            docker-compose ps
        fi
        
        echo "[SUCCESS] Application deployed successfully"
ENDSSH
    
    if [[ $? -eq 0 ]]; then
        log_success "Docker application deployed successfully"
    else
        error_exit "Failed to deploy Docker application" 7
    fi
}

# NGINX CONFIGURATION

configure_nginx() {
    log_info "=== Step 8: Configuring Nginx Reverse Proxy ==="
    
    local nginx_config="/etc/nginx/sites-available/${PROJECT_NAME}"
    local nginx_enabled="/etc/nginx/sites-enabled/${PROJECT_NAME}"
    
    ssh -i "$SSH_KEY_PATH" "${SSH_USER}@${SERVER_IP}" bash <<ENDSSH
        set -e
        
        echo "[INFO] Creating Nginx configuration..."
        sudo tee ${nginx_config} > /dev/null <<'EOF'
server {
    listen 80;
    server_name _;
    
    location / {
        proxy_pass http://localhost:${APP_PORT};
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection 'upgrade';
        proxy_set_header Host \$host;
        proxy_cache_bypass \$http_upgrade;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
    }
}
EOF
        
        echo "[INFO] Enabling site..."
        sudo ln -sf ${nginx_config} ${nginx_enabled}
        
        echo "[INFO] Removing default site..."
        sudo rm -f /etc/nginx/sites-enabled/default
        
        echo "[INFO] Testing Nginx configuration..."
        sudo nginx -t
        
        echo "[INFO] Reloading Nginx..."
        sudo systemctl reload nginx
        
        echo "[SUCCESS] Nginx configured successfully"
ENDSSH
    
    if [[ $? -eq 0 ]]; then
        log_success "Nginx reverse proxy configured successfully"
    else
        error_exit "Failed to configure Nginx" 8
    fi
}

# DEPLOYMENT VALIDATION

validate_deployment() {
    log_info "=== Step 9: Validating Deployment ==="
    
    # Validate Docker service
    log_info "Checking Docker service..."
    ssh -i "$SSH_KEY_PATH" "${SSH_USER}@${SERVER_IP}" "sudo systemctl is-active docker" &>/dev/null
    if [[ $? -eq 0 ]]; then
        log_success "Docker service is running"
    else
        log_warning "Docker service check failed"
    fi
    
    # Validate container
    log_info "Checking container status..."
    ssh -i "$SSH_KEY_PATH" "${SSH_USER}@${SERVER_IP}" "docker ps | grep -q ${PROJECT_NAME}"
    if [[ $? -eq 0 ]]; then
        log_success "Container is running"
    else
        log_warning "Container not found or not running"
    fi
    
    # Validate Nginx
    log_info "Checking Nginx service..."
    ssh -i "$SSH_KEY_PATH" "${SSH_USER}@${SERVER_IP}" "sudo systemctl is-active nginx" &>/dev/null
    if [[ $? -eq 0 ]]; then
        log_success "Nginx service is running"
    else
        log_warning "Nginx service check failed"
    fi
    
    # Test endpoint
    log_info "Testing application endpoint..."
    sleep 3
    if curl -f -s -o /dev/null "http://${SERVER_IP}"; then
        log_success "Application is accessible via HTTP"
    else
        log_warning "Application endpoint test failed (this may be normal if app needs time to start)"
    fi
    
    log_success "Deployment validation completed"
}

# CLEANUP MODE

perform_cleanup() {
    log_info "=== Cleanup Mode: Removing Deployed Resources ==="
    
    local remote_path="/home/${SSH_USER}/${PROJECT_NAME}"
    
    ssh -i "$SSH_KEY_PATH" "${SSH_USER}@${SERVER_IP}" bash <<ENDSSH
        set -e
        
        echo "[INFO] Stopping and removing containers..."
        docker stop ${PROJECT_NAME} 2>/dev/null || true
        docker rm ${PROJECT_NAME} 2>/dev/null || true
        
        echo "[INFO] Removing Docker images..."
        docker rmi ${PROJECT_NAME}:latest 2>/dev/null || true
        
        echo "[INFO] Removing project directory..."
        rm -rf ${remote_path}
        
        echo "[INFO] Removing Nginx configuration..."
        sudo rm -f /etc/nginx/sites-available/${PROJECT_NAME}
        sudo rm -f /etc/nginx/sites-enabled/${PROJECT_NAME}
        sudo nginx -t && sudo systemctl reload nginx
        
        echo "[SUCCESS] Cleanup completed"
ENDSSH
    
    log_success "All deployed resources removed"
}

# MAIN EXECUTION

main() {
    log_info "=========================================="
    log_info "  Automated Deployment Script Started"
    log_info "=========================================="
    log_info "Log file: ${LOG_FILE}"
    echo
    
    # Parse command line arguments
    if [[ "${1:-}" == "--cleanup" ]]; then
        CLEANUP_MODE=true
        log_info "Running in CLEANUP mode"
        
        # Still need some parameters for cleanup
        collect_user_input
        test_ssh_connection
        perform_cleanup
        
        log_success "=========================================="
        log_success "  Cleanup Completed Successfully!"
        log_success "=========================================="
        exit 0
    fi
    
    # Normal deployment flow
    collect_user_input
    clone_or_update_repository
    verify_docker_files
    test_ssh_connection
    setup_remote_environment
    transfer_files
    deploy_docker_application
    configure_nginx
    validate_deployment
    
    log_success "=========================================="
    log_success "  Deployment Completed Successfully!"
    log_success "=========================================="
    log_success "Application URL: http://${SERVER_IP}"
    log_success "Application Port: ${APP_PORT}"
    log_success "Log file: ${LOG_FILE}"
}

# Execute main function
main "$@"
