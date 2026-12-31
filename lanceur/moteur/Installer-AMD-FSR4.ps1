# Installer-AMD-FSR4.ps1
# Downloads AMD's official signed FidelityFX SDK 2.4.0 Vulkan runtime DLLs directly from
# AMD GPUOpen's official GitHub release into <Archstone>\amd\ (enabling FSR 4.1.2 AI Upscaling
# on Radeon RX 9000 / FSR 3.1 on other GPUs and AMD FSR Frame Generation).
# Only AMD-signed binaries are accepted by Archstone (WinVerifyTrust check in local-platform.cpp).
param([string]$Racine = '')
$ErrorActionPreference = 'Stop'
if (!$Racine) { $Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot) }
$amdDir = Join-Path $Racine 'amd'
[void](New-Item -ItemType Directory -Force -Path $amdDir)

$tag = 'v2.4.0'
$base = "https://github.com/GPUOpen-LibrariesAndSDKs/FidelityFX-SDK/raw/$tag/Kits/FidelityFX/signedbin"
$files = @(
    @{ Url = "$base/amd_fidelityfx_loader_vk.dll";          Dst = 'amd_fidelityfx_loader_vk.dll' },
    @{ Url = "$base/amd_fidelityfx_upscaler_vk.dll";        Dst = 'amd_fidelityfx_upscaler_vk.dll' },
    @{ Url = "$base/amd_fidelityfx_framegeneration_vk.dll"; Dst = 'amd_fidelityfx_framegeneration_vk.dll' }
)

Write-Host "Downloading official AMD-signed FidelityFX SDK $tag Vulkan runtime DLLs into $amdDir ..."
foreach ($f in $files) {
    $out = Join-Path $amdDir $f.Dst
    $tmp = "$out.tmp"
    Write-Host "  -> $($f.Dst)"
    Invoke-WebRequest -Uri $f.Url -OutFile $tmp -UseBasicParsing
    $sig = Get-AuthenticodeSignature -FilePath $tmp
    if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notmatch 'Advanced Micro Devices') {
        Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
        throw "Signature verification failed for $($f.Dst): status=$($sig.Status), signer=$($sig.SignerCertificate.Subject)"
    }
    Move-Item -LiteralPath $tmp -Destination $out -Force
    Write-Host "     Verified AMD signature ($(([math]::Round((Get-Item $out).Length / 1MB, 1))) MiB)"
}
Write-Host "Done! Launch Archstone normally to use AMD FSR 4.1.2 (RX 9000) / FSR 3.1."
Write-Host "Optional: set KYTY_FRAMEGEN_BACKEND=fsr before launching for AMD FSR SDK 2.4 Hardware Swapchain 2x Frame Generation."
