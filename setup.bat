@echo off
echo ==========================================
echo TapShare Initial Setup Script
echo ==========================================

echo Checking for Flutter...
where flutter >nul 2>nul
if %errorlevel% neq 0 (
    echo Error: Flutter is not installed or not in your PATH.
    echo Please install Flutter from https://docs.flutter.dev/get-started/install
    pause
    exit /b 1
)

echo Flutter found! Installing dependencies...
call flutter pub get

echo.
echo Running code generation...
call flutter pub run build_runner build --delete-conflicting-outputs

echo.
echo ==========================================
echo Setup complete! 
echo You can now connect an Android device and run:
echo    flutter run
echo ==========================================
pause
