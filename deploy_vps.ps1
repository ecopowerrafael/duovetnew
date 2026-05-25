param(
    [switch]$BackendOnly
)

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Definition
Set-Location $ScriptDir
# Configuration
$VPS_USER = "root"
$VPS_IP = "187.77.43.105"
$VPS_HOSTKEY = "ssh-ed25519 255 SHA256:oMzogR4s06C5sfjd0OmQQFqS6sg5s6zsLcNSjvkg2TI"
$REMOTE_DIR = "/var/www/duovet"
$REMOTE_TMP = "/tmp"

function Require-Command($Name) {
    $cmd = Get-Command $Name -ErrorAction SilentlyContinue
    if (-not $cmd) {
        Write-Error "$Name not found. Install it and try again."
        exit 1
    }
}

Require-Command "tar"
$DeployFrontend = -not $BackendOnly

if ($DeployFrontend) {
    Require-Command "npm"
    Require-Command "node"
}

$sshCmd = Get-Command "ssh" -ErrorAction SilentlyContinue
$scpCmd = Get-Command "scp" -ErrorAction SilentlyContinue
$HAS_OPENSSH = ($null -ne $sshCmd) -and ($null -ne $scpCmd)

$PSCP = Join-Path $env:TEMP "pscp.exe"
$PLINK = Join-Path $env:TEMP "plink.exe"
if (!(Test-Path $PSCP) -or !(Test-Path $PLINK)) {
    if (-not $HAS_OPENSSH) {
        Write-Error "pscp/plink not found in TEMP and OpenSSH ssh/scp not available. Install OpenSSH Client or download pscp/plink first."
        exit 1
    }
}

$PW_FILE = $null
$LOCAL_REMOTE_SCRIPT_FILE = $null
$AUTH_ARGS = @()
$OPENSSH_ARGS = @()
$USE_OPENSSH = $false
try {
    if ($DeployFrontend) {
        # Build frontend
        Write-Host "Installing frontend dependencies..."
        $cacheDir = Join-Path $ScriptDir ".deploy-cache"
        $lockPath = Join-Path $ScriptDir "package-lock.json"
        $lockHashPath = Join-Path $cacheDir "package-lock.sha256"
        $nodeModulesPath = Join-Path $ScriptDir "node_modules"
        $shouldInstall = $true

        if ((Test-Path $nodeModulesPath) -and (Test-Path $lockPath) -and (Test-Path $lockHashPath)) {
            $currentHash = (Get-FileHash -Algorithm SHA256 -Path $lockPath).Hash
            $cachedHash = (Get-Content -Path $lockHashPath -Raw).Trim()
            if ($cachedHash -eq $currentHash) {
                $shouldInstall = $false
            }
        }

        if ($shouldInstall) {
            npm ci
            if ($LASTEXITCODE -ne 0) {
                Write-Error "Frontend install failed"
                exit 1
            }

            if (Test-Path $lockPath) {
                New-Item -ItemType Directory -Force -Path $cacheDir | Out-Null
                $currentHash = (Get-FileHash -Algorithm SHA256 -Path $lockPath).Hash
                Set-Content -Path $lockHashPath -Value $currentHash -NoNewline
            }
        }
        else {
            Write-Host "Frontend dependencies already up to date. Skipping npm ci."
        }

        Write-Host "Building frontend..."
        npm run build
        if ($LASTEXITCODE -ne 0) {
            Write-Error "Frontend build failed"
            exit 1
        }
    }
    else {
        Write-Host "Backend-only mode enabled. Skipping frontend build."
    }

    # Compress backend
    Write-Host "Compressing backend..."
    tar --exclude=backend/node_modules --exclude=backend/.env --exclude=backend/uploads -czf backend.tar.gz backend

    if ($DeployFrontend) {
        # Compress frontend
        Write-Host "Compressing frontend..."
        tar -czf dist.tar.gz -C dist .
    }

    # Upload files using pscp
    Write-Host "Uploading files..."
    $VPS_KEY_FILE = $env:DUOVET_VPS_KEY_FILE
    if (-not $VPS_KEY_FILE) {
        $sshDir = Join-Path $HOME ".ssh"
        $candidateKeys = @(
            (Join-Path $sshDir "duovet.ppk"),
            (Join-Path $sshDir "duovet_deploy.ppk"),
            (Join-Path $sshDir "duovet_deploy_key.ppk"),
            (Join-Path $sshDir "id_ed25519.ppk"),
            (Join-Path $sshDir "id_rsa.ppk"),
            (Join-Path $sshDir "duovet"),
            (Join-Path $sshDir "duovet_deploy"),
            (Join-Path $sshDir "duovet_deploy_key"),
            (Join-Path $sshDir "id_ed25519"),
            (Join-Path $sshDir "id_rsa")
        )
        $VPS_KEY_FILE = $candidateKeys | Where-Object { Test-Path $_ } | Select-Object -First 1
    }

    if ($VPS_KEY_FILE) {
        if (!(Test-Path $VPS_KEY_FILE)) {
            Write-Error "SSH key file not found: $VPS_KEY_FILE"
            exit 1
        }
        if ($VPS_KEY_FILE.ToLower().EndsWith(".ppk")) {
            Write-Host "Using SSH key authentication (PuTTY PPK): $VPS_KEY_FILE"
            $AUTH_ARGS = @("-i", $VPS_KEY_FILE)
        }
        else {
            $sshCmd = Get-Command "ssh" -ErrorAction SilentlyContinue
            $scpCmd = Get-Command "scp" -ErrorAction SilentlyContinue
            if (-not $sshCmd -or -not $scpCmd) {
                Write-Error "OpenSSH ssh/scp not found. Install OpenSSH Client or provide a .ppk key in DUOVET_VPS_KEY_FILE."
                exit 1
            }

            Write-Host "Using SSH key authentication (OpenSSH): $VPS_KEY_FILE"
            $USE_OPENSSH = $true
            $OPENSSH_ARGS = @(
                "-i", $VPS_KEY_FILE,
                "-o", "BatchMode=yes",
                "-o", "StrictHostKeyChecking=accept-new"
            )
        }
    }
    else {
        $VPS_PASSWORD = $env:DUOVET_VPS_PASSWORD
        if (-not $VPS_PASSWORD) {
            $secure = Read-Host "VPS password" -AsSecureString
            $bstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
            $VPS_PASSWORD = [System.Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
            [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
        }

        $PW_FILE = Join-Path $env:TEMP "duovet_pw.txt"
        Set-Content -Path $PW_FILE -Value $VPS_PASSWORD -NoNewline
        $AUTH_ARGS = @("-pwfile", $PW_FILE)
    }

    $UploadFiles = @("backend.tar.gz")
    if ($DeployFrontend) {
        $UploadFiles += "dist.tar.gz"
    }

    $REMOTE_SCRIPT_FILE_NAME = "duovet_remote_deploy.sh"

    if ($USE_OPENSSH) {
        & scp @OPENSSH_ARGS @UploadFiles "${VPS_USER}@${VPS_IP}:${REMOTE_TMP}/"
    }
    else {
        & $PSCP -batch -hostkey $VPS_HOSTKEY @AUTH_ARGS @UploadFiles ${VPS_USER}@${VPS_IP}:${REMOTE_TMP}/
    }
    if ($LASTEXITCODE -ne 0) {
        Write-Error "Upload failed"
        exit 1
    }

    # Execute remote commands using plink
    Write-Host "Deploying on server..."
    $FRONTEND_REMOTE_BLOCK = @'
    tar -xzf __REMOTE_TMP__/dist.tar.gz -C __REMOTE_DIR__
'@
    $REMOTE_TMP_CLEANUP = "rm -f __REMOTE_TMP__/backend.tar.gz"
    if ($DeployFrontend) {
        $REMOTE_TMP_CLEANUP += " __REMOTE_TMP__/dist.tar.gz"
    }
    else {
        $FRONTEND_REMOTE_BLOCK = ""
    }

    $REMOTE_SCRIPT_TEMPLATE = @'

    mkdir -p __REMOTE_DIR__

    if [ -f __REMOTE_DIR__/backend/.env ]; then
        cp __REMOTE_DIR__/backend/.env __REMOTE_TMP__/.env.bak
    fi

    if [ -d __REMOTE_DIR__/backend/uploads ]; then
        mv __REMOTE_DIR__/backend/uploads __REMOTE_TMP__/uploads_backup
    fi

    rm -rf __REMOTE_DIR__/backend
    tar -xzf __REMOTE_TMP__/backend.tar.gz -C __REMOTE_DIR__

    if [ -d __REMOTE_TMP__/uploads_backup ]; then
        mv __REMOTE_TMP__/uploads_backup __REMOTE_DIR__/backend/uploads
    fi

    if [ -f __REMOTE_TMP__/.env.bak ]; then
        mv __REMOTE_TMP__/.env.bak __REMOTE_DIR__/backend/.env
    fi
    
__FRONTEND_DEPLOY_BLOCK__
    
    cd __REMOTE_DIR__/backend

    if [ -f package-lock.json ]; then
        LOCK_HASH_FILE=.deploy_package_lock.sha256
        if command -v sha256sum >/dev/null 2>&1; then
            CUR_HASH=$(sha256sum package-lock.json | awk '{print $1}')
            OLD_HASH=$(cat $LOCK_HASH_FILE 2>/dev/null || echo '')
            if [ -d node_modules ] && [ "$CUR_HASH" = "$OLD_HASH" ]; then
                echo 'Dependencies unchanged. Skipping npm install.'
            else
                npm ci --omit=dev || npm install --omit=dev
                echo "$CUR_HASH" > $LOCK_HASH_FILE
            fi
        else
            npm ci --omit=dev || npm install --omit=dev
        fi
    else
        npm install --omit=dev
    fi
    
    echo 'Running schema migration...'
    node migrate_fix_schema.js

    __REMOTE_TMP_CLEANUP__

    if pm2 describe duovet-api >/dev/null 2>&1; then
        pm2 restart duovet-api
    else
        pm2 start deploy/ecosystem.config.js --only duovet-api
    fi
'@
    $REMOTE_SCRIPT = $REMOTE_SCRIPT_TEMPLATE.Replace("__FRONTEND_DEPLOY_BLOCK__", $FRONTEND_REMOTE_BLOCK).Replace("__REMOTE_TMP_CLEANUP__", $REMOTE_TMP_CLEANUP).Replace("__REMOTE_DIR__", $REMOTE_DIR).Replace("__REMOTE_TMP__", $REMOTE_TMP)
    $REMOTE_SCRIPT_LF = ($REMOTE_SCRIPT -replace "`r`n", "`n").TrimEnd("`n") + "`n"
    $LOCAL_REMOTE_SCRIPT_FILE = Join-Path $env:TEMP $REMOTE_SCRIPT_FILE_NAME
    Set-Content -Path $LOCAL_REMOTE_SCRIPT_FILE -Value $REMOTE_SCRIPT_LF -NoNewline -Encoding Ascii
    $UploadFiles += $LOCAL_REMOTE_SCRIPT_FILE

    if ($USE_OPENSSH) {
        & scp @OPENSSH_ARGS $LOCAL_REMOTE_SCRIPT_FILE "${VPS_USER}@${VPS_IP}:${REMOTE_TMP}/"
    }
    else {
        & $PSCP -batch -hostkey $VPS_HOSTKEY @AUTH_ARGS $LOCAL_REMOTE_SCRIPT_FILE ${VPS_USER}@${VPS_IP}:${REMOTE_TMP}/
    }
    if ($LASTEXITCODE -ne 0) {
        Write-Error "Remote script upload failed"
        exit 1
    }

    if ($USE_OPENSSH) {
        & ssh @OPENSSH_ARGS "${VPS_USER}@${VPS_IP}" "bash ${REMOTE_TMP}/${REMOTE_SCRIPT_FILE_NAME}"
    }
    else {
        & $PLINK -batch -hostkey $VPS_HOSTKEY @AUTH_ARGS ${VPS_USER}@${VPS_IP} "bash ${REMOTE_TMP}/${REMOTE_SCRIPT_FILE_NAME}"
    }
    if ($LASTEXITCODE -ne 0) {
        Write-Error "Remote deploy failed"
        exit 1
    }

    Write-Host "Deployment complete!"
}
finally {
    if ($PW_FILE -and (Test-Path $PW_FILE)) { Remove-Item $PW_FILE -ErrorAction SilentlyContinue }
    if ($LOCAL_REMOTE_SCRIPT_FILE -and (Test-Path $LOCAL_REMOTE_SCRIPT_FILE)) { Remove-Item $LOCAL_REMOTE_SCRIPT_FILE -ErrorAction SilentlyContinue }
    if (Test-Path "backend.tar.gz") { Remove-Item "backend.tar.gz" -ErrorAction SilentlyContinue }
    if (Test-Path "dist.tar.gz") { Remove-Item "dist.tar.gz" -ErrorAction SilentlyContinue }
}
