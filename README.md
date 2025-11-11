# Automated Deployment Bash Script

This is  production-grade Bash script that automates the setup, deployment, and configuration of Dockerized applications on remote Linux servers.

## Features

- **Comprehensive Input Validation** - Validates URLs, IP addresses, ports, and file paths
- **Git Repository Management** - Clones or updates repositories with PAT authentication
- **Automated Environment Setup** - Installs Docker, Docker Compose, and Nginx
- **Docker Deployment** - Supports both Dockerfile and docker-compose.yml
- **Nginx Reverse Proxy** - Automatically configures Nginx as a reverse proxy
- **Error Handling** - Robust error handling with meaningful exit codes
- **Detailed Logging** - Timestamped logs for all operations
- **Idempotent Operations** - Safe to re-run without breaking existing setups
- **Cleanup Mode** - Optional flag to remove all deployed resources
- **POSIX Compliant** - Follows shell scripting best practices

## Prerequisites

### Local Machine Requirements
- Bash 4.0 or higher
- Git installed
- SSH client
- rsync installed

### Remote Server Requirements
- Ubuntu/Debian-based Linux distribution
- SSH access with key-based authentication
- Sudo privileges for the SSH user
- Minimum 2GB RAM recommended
- 10GB free disk space

## Installation

1. Clone or download the script:
```bash
git clone <your-repo-url>
cd <repository-name>
```

2. Make the script executable:
```bash
chmod +x deploy.sh
```

## Usage

### Standard Deployment

Run the script:
```bash
./deploy.sh
```

The script will prompt you for the following information:

1. **Git Repository URL** - The HTTPS URL of your Git repository
2. **Personal Access Token (PAT)** - GitHub/GitLab token for authentication
3. **Branch Name** - Branch to deploy (default: main)
4. **SSH Username** - Username for remote server access
5. **Server IP Address** - IP address of the remote server
6. **SSH Key Path** - Path to your SSH private key (default: ~/.ssh/id_rsa)
7. **Application Port** - Internal port your application runs on

### Cleanup Mode

To remove all deployed resources:
```bash
./deploy.sh --cleanup
```

This will:
- Stop and remove Docker containers
- Remove Docker images
- Delete project files
- Remove Nginx configuration

## Step-by-Step Process

### Step 1: Parameter Collection
- Prompts for and validates all required inputs
- Ensures data integrity before proceeding

### Step 2: Repository Management
- Clones repository if not exists, or pulls latest changes
- Switches to specified branch
- Authenticates using PAT

### Step 3: Docker File Verification
- Checks for Dockerfile or docker-compose.yml
- Determines deployment strategy

### Step 4: SSH Connection Test
- Verifies SSH connectivity to remote server
- Validates credentials and key

### Step 5: Remote Environment Setup
- Updates system packages
- Installs Docker, Docker Compose, and Nginx
- Configures services to start on boot
- Adds user to docker group

### Step 6: File Transfer
- Syncs project files to remote server using rsync
- Excludes unnecessary files (.git, node_modules, logs)

### Step 7: Docker Deployment
- Stops existing containers (idempotent)
- Builds Docker image or runs docker-compose
- Starts containers with restart policy

### Step 8: Nginx Configuration
- Creates reverse proxy configuration
- Routes port 80 to application port
- Tests and reloads Nginx

### Step 9: Deployment Validation
- Verifies Docker service status
- Checks container health
- Tests Nginx proxy
- Validates HTTP endpoint accessibility

## Exit Codes

| Code | Description |
|------|-------------|
| 0 | Success |
| 1 | General error or invalid input |
| 2 | Git/Repository error |
| 3 | Docker file verification failed |
| 4 | SSH connection failed |
| 5 | Remote environment setup failed |
| 6 | File transfer failed |
| 7 | Docker deployment failed |
| 8 | Nginx configuration failed |
| 130 | Script interrupted (Ctrl+C) |

## Logging

All operations are logged to timestamped files:
```
deploy_YYYYMMDD_HHMMSS.log
```

Log levels:
- **[INFO]** - Informational messages
- **[SUCCESS]** - Successful operations
- **[WARNING]** - Non-critical issues
- **[ERROR]** - Critical failures

## Example Workflow

```bash
$ ./deploy.sh

[INFO] ========================================
[INFO]   Automated Deployment Script Started
[INFO] ========================================
[INFO] Log file: ./deploy_20241110_143025.log

[INFO] === Collecting Deployment Parameters ===
Enter Git Repository URL: https://github.com/username/myapp.git
Enter Personal Access Token (PAT): ****
Enter branch name (default: main): develop
Enter remote server SSH username: ubuntu
Enter remote server IP address: 192.168.1.100
Enter SSH key path (default: ~/.ssh/id_rsa): 
Enter application internal port: 3000

[SUCCESS] All parameters collected successfully
[INFO] === Step 2: Cloning/Updating Repository ===
...
[SUCCESS] Deployment Completed Successfully!
[SUCCESS] Application URL: http://192.168.1.100
```

## Security Considerations

1. **PAT Security**
   - PAT is only used in memory and not stored
   - Consider using environment variables for automation

2. **SSH Keys**
   - Use dedicated deployment keys
   - Ensure proper key permissions (600)
   - Never commit keys to version control

3. **Nginx Configuration**
   - Default configuration accepts all server names
   - Customize for production use with specific domains
   - Consider implementing SSL/TLS (Let's Encrypt)

4. **Docker Security**
   - Containers run with restart policy
   - Consider implementing health checks
   - Use non-root users in containers

## Troubleshooting

### SSH Connection Fails
```bash
# Test SSH manually
ssh -i ~/.ssh/id_rsa username@server-ip

# Check key permissions
chmod 600 ~/.ssh/id_rsa
```

### Docker Installation Issues
```bash
# SSH into server and check Docker
ssh username@server-ip
docker --version
sudo systemctl status docker
```

### Container Not Starting
```bash
# Check container logs
ssh username@server-ip
docker logs <container-name>
```

### Nginx Configuration Error
```bash
# Test Nginx config
ssh username@server-ip
sudo nginx -t
sudo systemctl status nginx
```

## Customization

### Modifying Nginx Configuration
Edit the `configure_nginx()` function to add:
- Custom domain names
- SSL certificates
- Additional proxy headers
- Rate limiting
- Custom error pages

### Adding Environment Variables
Modify the `deploy_docker_application()` function to include:
```bash
docker run -d \
    --name ${PROJECT_NAME} \
    -e DATABASE_URL=value \
    -e API_KEY=value \
    ...
```

### Multiple Environments
Create separate scripts or use environment-specific branches:
```bash
./deploy.sh  # Prompts for staging/production
```

## Best Practices

1. **Test in Staging First**
   - Always test deployments in a staging environment
   - Validate all functionality before production

2. **Backup Strategy**
   - Backup databases before deployment
   - Keep previous Docker images for rollback

3. **Monitoring**
   - Implement health checks
   - Set up log aggregation
   - Configure alerting

4. **Documentation**
   - Document application-specific requirements
   - Keep deployment runbooks updated

## Contributing

This script was developed as part of the DevOps Intern Stage 1 Task. For improvements or issues:

1. Fork the repository
2. Create a feature branch
3. Submit a pull request with detailed description

## License

This project is provided as-is for educational and production use.

## Author

DevOps Intern - Automated Deployment Task

## Changelog

### Version 1.0.0 (2024-11-10)
- Initial release
- Complete deployment automation
- Error handling and logging
- Cleanup mode implementation
- Full documentation

## Additional Resources

- [Docker Documentation](https://docs.docker.com/)
- [Nginx Documentation](https://nginx.org/en/docs/)
- [Git Authentication](https://docs.github.com/en/authentication)
- [SSH Key Management](https://www.ssh.com/academy/ssh/keygen)

---

**Note**: This script is designed for Ubuntu/Debian-based systems. For other Linux distributions, modify the package manager commands accordingly.
