@echo off
echo ==========================================
echo TapShare Multi-Device Deploy ^& Test Wrapper
echo ==========================================

:: Move back to root directory so flutter paths and python paths match
cd ..

:: Check if Python is installed
python --version >nul 2>&1
if %errorlevel% neq 0 (
    echo Error: Python is not installed or not in your PATH.
    echo Please install Python to use the multi-device deploy script.
    pause
    exit /b 1
)

:: Run the python script and pass all arguments
python scripts\deploy_and_test.py %*

pause
