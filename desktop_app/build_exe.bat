@echo off
echo Installing PyWebView and PyInstaller...
py -3.12 -m pip install pywebview pyinstaller

echo Building MediRoyalERP.exe...
py -3.12 -m PyInstaller --onefile --windowed --name MediRoyalERP medi_royal_app.py

echo Copying server_url.txt to dist...
copy /Y server_url.txt dist\server_url.txt

echo Done! Your app is ready at dist\MediRoyalERP.exe
pause
