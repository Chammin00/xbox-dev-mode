Drop any downloaded .msix, .msixbundle, .appx, or .appxbundle files into this folder.
If a package requires dependency files (such as Microsoft.VCLibs*.appx), place them in a
subfolder named "dependencies" inside this folder.

Run scripts\Get-XboxDevPackages.ps1 to automatically download available GitHub releases,
then run scripts\Deploy-XboxDevPackages.ps1 to batch-install everything to your Xbox.
