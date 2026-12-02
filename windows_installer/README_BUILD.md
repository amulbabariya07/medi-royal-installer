# Medi Royal ERP - Fast One-Shot Windows Installer (`MediRoyalERP_Setup.exe`)

હવે **1 કલાકની Compression/Extraction ની ઝંઝટ પૂરી!**
- `MediRoyalERP_Setup.exe` ફક્ત **~15 MB** નું છે અને **`ONE_CLICK_BUILD.bat` ફક્ત ~15–20 સેકન્ડમાં** બની જાય છે.
- જ્યારે તમે **`MediRoyalERP_Setup.exe`** રન કરો છો ત્યારે એક **લાઇવ પ્રોગ્રેસ વિન્ડો** ખૂલે છે, જે દરેક સ્ટેપ (અને દરેક સ્ટેપમાં કેટલી સેકન્ડ લાગી) પ્રિન્ટ કરે છે:
  1. જૂનું બધું (Services, Port 8069 process, Python/Libs, PGData, Odoo, Addons, Filestore) Clean Delete & Reset કરે છે (`cache\` સુરક્ષિત રાખીને).
  2. VC++, Edge WebView2, MinGit (જો Git ન હોય તો), NSSM, wkhtmltopdf સેટ કરે છે.
  3. Isolated Portable Python 3.12 + બધી Odoo 19 & `auto_database_backup` લાઇબ્રેરીઓ ઇન્સ્ટોલ કરે છે.
  4. Portable PostgreSQL 16 (`--locale=C -E UTF8`, auto free port 5432/5433) ઇન્સ્ટોલ કરી સર્વિસ સ્ટાર્ટ કરે છે.
  5. GitHub પરથી સીધું `https://github.com/odoo/odoo.git` (`--branch 19.0 --depth 1`) અને `https://github.com/amulbabariya07/medi-royal-erp.git` (`--branch main --depth 1`) clone કરે છે.
  6. `odoo.conf` બનાવીને `medi_royal_erp` DB અને બધા 22 કસ્ટમ મોડ્યુલ્સ ઇન્સ્ટોલ કરે છે (અથવા `initial_db\*.zip` મૂકેલું હોય તો restore કરે છે).
  7. `MediRoyalOdoo` ઓટો-સ્ટાર્ટ Windows Service + Firewall Port `8069` સેટ કરી `http://127.0.0.1:8069` ચકાસીને `MediRoyalERP.exe` ચાલુ કરે છે!

---

## કેવી રીતે વાપરવું?
1. Windows પર `windows_installer\ONE_CLICK_BUILD.bat` પર **ડબલ-ક્લિક** કરો → **~15 સેકન્ડમાં** `Output\MediRoyalERP_Setup.exe` તૈયાર!
2. **Main PC (PC-1)** પર `MediRoyalERP_Setup.exe` રન કરો → **"Main Server + Desktop App"** પસંદ કરો → લાઇવ પ્રોગ્રેસ જુઓ → **Finish** પર App ખૂલી જશે (`admin` / `admin`).
3. *(જો ફરી Clean Reset કરીને નવેસરથી નાખવું હોય, તો બસ ફરી `MediRoyalERP_Setup.exe` રન કરો — જૂનું બધું delete કરીને નવેસરથી સેટ થઈ જશે!)*
4. **બીજા Office PC (PC-2, PC-3)** પર એ જ **`MediRoyalERP_Setup.exe`** રન કરો → **"Client Workstation Only"** → PC-1 નો IP નાખો → 10 સેકન્ડમાં તૈયાર!
