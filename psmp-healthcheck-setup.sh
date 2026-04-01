#!/bin/bash

# ==============================================================================
# Script Name: psmp_healthcheck_setup.sh
# Description: PSMP Health Check (Plain Text) with Dynamic Port Detection.
# Version:     7.2 (English Comments - Dynamic Conflict Resolution)
# ==============================================================================

# --- Variables ---
LOG_FILE="/var/log/psmp_health.log"
CGI_PATH="/var/www/cgi-bin/psmpstatus"
HTTPD_CONF="/etc/httpd/conf.d/psmp_healthcheck.conf"

# --- Colors ---
GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
NC='\033[0m'

echo -e "${YELLOW}Starting PSMP Health Check Setup (v7.2)...${NC}"

# 1. Root and Dependency Check
if [[ $EUID -ne 0 ]]; then
   echo -e "${RED}Error: This script must be run as root.${NC}"
   exit 1
fi

# Install Apache and SSL module
echo -e "${YELLOW}[1/6] Checking/Installing Apache dependencies...${NC}"
yum install -y httpd mod_ssl >/dev/null 2>&1

# 2. Dynamic Port 443 Conflict Resolution
echo -e "${YELLOW}[2/6] Detecting Port 443 conflicts...${NC}"
# Check if port 443 is already occupied (e.g., Podman/Docker for HTML5GW)
if ss -tulpn | grep -q ":443 "; then
    OCCUPIER=$(ss -tulpn | grep ":443 " | awk '{print $7}' | cut -d'"' -f2 | head -n1)
    echo -e "${YELLOW}Notice: Port 443 is already in use by '${OCCUPIER}'.${NC}"
    
    # Disable Apache's default SSL 'Listen 443' to prevent startup failure
    if [ -f /etc/httpd/conf.d/ssl.conf ]; then
        sed -i 's/^Listen 443/#Listen 443/g' /etc/httpd/conf.d/ssl.conf
        echo "Action: Commented 'Listen 443' in ssl.conf to bypass conflict."
    fi
else
    echo -e "${GREEN}Port 443 is free. Apache SSL configuration remains default.${NC}"
fi

# Clean up previous PSMP-related configs to avoid AH00671 overlaps
rm -f /etc/httpd/conf.d/psmp_*.conf

# 3. Plain Text CGI Logic
echo -e "${YELLOW}[3/6] Generating CGI health check script...${NC}"
cat << 'EOF' > "$CGI_PATH"
#!/bin/bash
# CyberArk PSMP Health Check - Plain Text Response
TIMESTAMP=$(date '+%Y-%m-%d %H:%M:%S')
SERVICE="psmpsrv"

# Check if the PSMP service is active
if systemctl is-active --quiet "$SERVICE"; then
    HTTP_ST="200 OK"
    BODY="PASS"
    EXIT_CODE=0
else
    HTTP_ST="503 Service Unavailable"
    BODY="FAIL"
    EXIT_CODE=1
fi

# Log the check result for monitoring purposes
echo "[$TIMESTAMP] IP: $REMOTE_ADDR | Status: $HTTP_ST | Response: $BODY" >> /var/log/psmp_health.log

# Output standard HTTP headers and body
echo "Status: $HTTP_ST"
echo "Content-type: text/plain"
echo ""
echo "$BODY"
exit $EXIT_CODE
EOF

# Set executable permissions and ownership for Apache
chmod +x "$CGI_PATH"
chown apache:apache "$CGI_PATH"
# Initialize log file with correct write permissions
touch "$LOG_FILE"
chown apache:apache "$LOG_FILE"
chmod 664 "$LOG_FILE"

# 4. Apache Configuration (Port 80)
echo -e "${YELLOW}[4/6] Applying Apache virtual configuration...${NC}"
cat << EOF > "$HTTPD_CONF"
# Dedicated endpoint for PSMP Monitoring
ServerName localhost

ScriptAlias /healthcheck/psmpstatus "$CGI_PATH"

<Location /healthcheck/psmpstatus>
    Options +ExecCGI
    AddHandler cgi-script .sh .cgi
    Require all granted
</Location>
EOF

# 5. Security: SELinux & Firewall
echo -e "${YELLOW}[5/6] Configuring SELinux and Firewall rules...${NC}"

# Enable CGI execution in SELinux
setsebool -P httpd_enable_cgi 1 2>/dev/null
# Set file contexts for script execution and log writing
semanage fcontext -a -t httpd_sys_script_exec_t "$CGI_PATH" 2>/dev/null
semanage fcontext -a -t httpd_sys_rw_content_t "$LOG_FILE" 2>/dev/null
restorecon -v "$CGI_PATH" "$LOG_FILE" >/dev/null

# Dynamic Firewall Detection (firewalld / nftables / iptables)
if systemctl is-active --quiet firewalld; then
    echo "Detected firewalld: Opening TCP/80..."
    firewall-cmd --permanent --add-port=80/tcp >/dev/null 2>&1
    firewall-cmd --reload >/dev/null 2>&1
    FW_TYPE="firewalld"

elif systemctl is-active --quiet nftables; then
    echo "Detected nftables: Adding rule to accept TCP/80..."
    if nft list tables | grep -q "inet filter"; then
        nft add rule inet filter input tcp dport 80 accept
    else
        nft add table inet psmp_filter 2>/dev/null
        nft add chain inet psmp_filter input { type filter hook input priority 0 \; } 2>/dev/null
        nft add rule inet psmp_filter input tcp dport 80 accept
    fi
    FW_TYPE="nftables"

elif systemctl is-active --quiet iptables; then
    echo "Detected iptables: Opening TCP/80..."
    iptables -I INPUT -p tcp --dport 80 -j ACCEPT
    service iptables save >/dev/null 2>&1
    FW_TYPE="iptables"
else
    echo -e "${YELLOW}Warning: No active firewall service detected.${NC}"
    FW_TYPE="none"
fi

# 6. Service Restart and Local Validation
echo -e "${YELLOW}[6/6] Restarting Apache service...${NC}"
systemctl enable httpd --now >/dev/null 2>&1
systemctl restart httpd

# Final Check
if systemctl is-active --quiet httpd; then
    STATUS_OUT=$(curl -s http://localhost/healthcheck/psmpstatus)
    echo -e "${GREEN}SUCCESS: Health check is active.${NC}"
    echo "------------------------------------------------"
    echo "Firewall Management: $FW_TYPE"
    echo "Endpoint URL: http://$(hostname -I | awk '{print $1}')/healthcheck/psmpstatus"
    echo "Current Status: $STATUS_OUT"
    echo "------------------------------------------------"
else
    echo -e "${RED}FAILURE: Apache service did not start correctly.${NC}"
    apachectl configtest
fi