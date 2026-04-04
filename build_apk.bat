@echo off
pushd C:\Users\exelt\Documents\Project\unCloud
echo Building from: %CD%
C:\flutter\bin\flutter.bat build apk --debug
echo EXIT_CODE=%ERRORLEVEL%
popd
