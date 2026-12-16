@echo off
REM Copyright 2025-2026 Coder, Kyle J. (github.com/KCoderVA)
REM Licensed under the Apache License, Version 2.0. See LICENSE.
REM Staff double-click a shortcut to this file. It only starts Launch-Scheduler.ps1 from the same folder.
REM If VA policy blocks -ExecutionPolicy Bypass or unsigned scripts, see docs/research/v0.1.0_feasibilityAndSecurity.md (code signing).
powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0Launch-Scheduler.ps1"
