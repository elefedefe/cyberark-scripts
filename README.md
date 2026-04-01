# cyberark-scripts
# CyberArk Automation & Utility Scripts

A collection of specialized scripts for **CyberArk PAM (Privileged Access Manager)** environments. These tools are designed to automate deployment, monitoring, and maintenance of CyberArk components on RHEL-based systems.

## 🗂️ Script Inventory

| Script Name | Target Component | Description |
| :--- | :--- | :--- |
| `psmp-healthcheck-setup.sh` | PSMP | Configures a lightweight HTTP health check for Load Balancer monitoring. |
| `(upcoming-script).sh` | Vault/CPM/PVWA | *Reserved for future automation utilities.* |

---

## 🚦 1. PSMP Health Check Setup (`psmp-healthcheck-setup.sh`)

This script creates a dedicated HTTP endpoint on the PSMP server. It allows Load Balancers (like Citrix NetScaler, HAProxy, or F5) to verify if the PSMP service is truly functional, rather than just checking if the SSH port (22) is open.

### 🚀 Key Features
- **Service Verification:** Directly monitors the `psmpsrv` systemd service status.
- **Dynamic Port Detection:** Checks if port **443** is already occupied (e.g., by **HTML5 Gateway** in Podman/Docker) and automatically adjusts Apache to prevent conflicts.
- **Security Automated:** - Configures **SELinux** contexts for CGI execution and logging.
  - Detects and updates **firewalld**, **nftables**, or **iptables** rules.
- **Clean Output:** Returns a plain text `PASS` or `FAIL` response for easy integration.

### 📦 Installation & Usage
1. Clone the repository to your PSMP server:
   ```bash
   git clone [https://github.com/YOUR_USERNAME/cyberark-scripts.git](https://github.com/YOUR_USERNAME/cyberark-scripts.git)
   cd cyberark-scripts