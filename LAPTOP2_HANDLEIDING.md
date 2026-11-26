# Aansluiten en testen op Windows

## 1. Benodigd en kabels

- Z7-Nano met voeding en USB-JTAG naar laptop 1.
- Laptop 1 Ethernet naar **PS ETH**, bestaande 192.168.2.1/24-configuratie.
- Laptop 2 Ethernet rechtstreeks naar **PL ETH**, geschikte Cat5e/Cat6-kabel.
- Laptop 2: Python 3 met Tkinter (standaard bij de gebruikelijke Windows-installer).
- Deze eerste PHY-versie vereist **1 Gbps full duplex**. Laat Speed & Duplex op
  Auto Negotiation. Een 100-Mbit/s-adapter wordt niet ondersteund.

Laptop 1 en laptop 2 mogen geen netwerkbridge/internetdeling tussen deze
Ethernetverbindingen hebben. Wi-Fi is niet nodig voor de test.

## 2. Ontvanger kopiëren en adapter identificeren

Pak `laptop2_receiver.zip` uit op laptop 2, bijvoorbeeld in `C:\DataDiode`.
De bestanden `receiver.py` en `protocol.py` moeten bij elkaar staan.
Open PowerShell en controleer:

```powershell
py --version
Get-NetAdapter | Format-Table Name,InterfaceDescription,Status,LinkSpeed
Get-NetIPAddress -AddressFamily IPv4 | Format-Table InterfaceAlias,IPAddress,PrefixLength
Get-NetRoute -AddressFamily IPv4 | Format-Table InterfaceAlias,DestinationPrefix,NextHop
```

Kies de adapter die fysiek met PL ETH verbonden is. Noteer de naam. Als
192.168.3.0/24 al door een andere adapter/VPN wordt gebruikt, stop deze
netwerkconfiguratiestap en meld dat conflict; de vaste zenderadressen moeten
dan samen met de handleiding worden aangepast.

## 3. IP-adres en firewall

Open **PowerShell als administrator**. Vervang hieronder alleen de adapternaam
door de werkelijk gevonden naam. Gebruik geen Wi-Fi- of PS-Ethernetadapter.

```powershell
$diodeAdapter = 'Ethernet'
Get-NetIPConfiguration -InterfaceAlias $diodeAdapter | Format-List
Get-NetIPInterface -InterfaceAlias $diodeAdapter -AddressFamily IPv4 | Format-List
```

Noteer de oude DHCP/static-instellingen zodat je die later kunt herstellen.
Stel via **Instellingen → Netwerk en internet → Geavanceerde netwerkinstellingen
→ Meer netwerkadapteropties → geselecteerde adapter → Eigenschappen → IPv4** in:

- IP-adres: **192.168.3.1**
- Subnetmasker: **255.255.255.0**
- Standaardgateway: **leeg**
- DNS: **leeg**

Controleer daarna in administrator-PowerShell en voeg een gerichte regel toe:

```powershell
Get-NetIPAddress -InterfaceAlias $diodeAdapter -AddressFamily IPv4
$diodePython = (py -c "import sys; print(sys.executable)").Trim()
New-NetFirewallRule -DisplayName 'DataDiode UDP 5002' -Direction Inbound -Action Allow -Protocol UDP -LocalPort 5002 -RemoteAddress 192.168.3.2 -RemotePort 5002 -InterfaceAlias $diodeAdapter -Program $diodePython -Profile Any
```

Schakel de firewall niet volledig uit. De regel is beperkt tot deze adapter,
Python-installatie, bron-IP en UDP-poorten. De ontvanger gebruikt een wildcard
bind-adres omdat de pakketten aan subnetbroadcast 192.168.3.255 zijn gericht.
De bronfilter is geen authenticatie; een ander apparaat kan die bron nabootsen.

## 4. Board starten (laptop 1)

Vanuit de nieuwe projectmap, met USB-JTAG en voeding aangesloten:

```powershell
cd 'C:\Users\barts\Documents\ChatGPT\Project Data-diode\data_diode_prototype'
.\scripts\run.ps1 program
python .\client.py STATUS
python .\client.py TXSTATUS
```

Wacht enkele seconden op autonegotiation. STATUS moet versie **00020000**
tonen. TXSTATUS toont lokaal uitgestuurde frames; deze teller bewijst geen
ontvangst op laptop 2.

Controleer op **laptop 2** opnieuw:

```powershell
Get-NetAdapter | Format-Table Name,Status,LinkSpeed
```

De gekozen adapter moet **Up / 1 Gbps** tonen. Bij Down: controleer voeding,
programmering, PL ETH versus PS ETH, kabel en adapter. Bij een 100-Mbit/s-adapter
is een geschikte gigabitadapter nodig voor deze versie. Ping naar 192.168.3.2
werkt bewust niet: er is geen PL-ontvangstpad of ICMP-stack.

## 5. Ontvanger starten (laptop 2)

In gewone PowerShell:

```powershell
cd C:\DataDiode
py .\receiver.py --log ontvangst.jsonl
```

Binnen circa twee seconden verschijnt de actuele ledtoestand door het
periodieke statusbericht. Zonder nieuwe pakketten wordt de weergave na drie
seconden geel met **GEEN ACTUELE DATA**. De laatst bekende waarde blijft bij
de details staan. Alleen de ontvanger starten verandert niets op het board.

Geen Tkinter beschikbaar? Gebruik:

```powershell
py .\receiver.py --console --log ontvangst.jsonl
```

Start slechts één ontvanger per poort. Stop met het vensterkruisje of Ctrl+C.
Een JSONL-log kan bij een lange test groot worden; kies per test een nieuw
bestand en archiveer logs daarna. Er worden geen Python-pakketten geïnstalleerd.

## 6. Acceptatietests

Voer commando's op laptop 1 uit terwijl de ontvanger op laptop 2 draait.

```powershell
python .\client.py LED 1
python .\client.py LED 0
python .\client.py LED 1
python .\client.py LED 1
python .\client.py TXSTATUS
python .\client.py --test
```

Controleer:

1. D3 en de indicator op laptop 2 volgen 1 en 0. `OK LED` op laptop 1 bevestigt
   alleen lokale verwerking; controleer de ontvangst afzonderlijk.
2. Beide laatste `LED 1`-commando's leveren afzonderlijke type-1-events met
   verschillende eventvolgnummers op, ook al verandert de indicator niet.
3. Zonder commando's blijft ongeveer één type-2-statusbericht per seconde komen.
4. Sluit de ontvanger, stuur `LED 0`, start de ontvanger weer: actuele toestand
   verschijnt door status, zonder opnieuw een commando te sturen.
5. Trek alleen de PL-kabel los. Na drie seconden is de weergave verouderd.
   Laptop 1 blijft bruikbaar. Stuur enkele commando's: die worden niet voor
   latere aflevering bewaard. Sluit de kabel weer aan; na linkherstel herstellen
   nieuwe statusberichten de actuele weergave. Er mogen volgnummergaten zijn.
6. Laat de ontvanger open en voer opnieuw `run.ps1 program` uit. Een nieuwe
   sessie wordt geteld als herstart, de led begint uit. Tijdens de herstart is
   een korte periode zonder actuele data normaal.
7. Laat minstens tien minuten draaien en wissel de led regelmatig. Noteer
   gaten, duplicaten, ongeldige berichten en eventuele uitval.

## 7. Retourverkeer aanbieden

Dit is een aanvullende fysieke test; het ontbreken van het digitale retourpad
wordt ook door netlistinspectie onderbouwd. Noteer eerst op laptop 1 `STATUS`.
Stuur gedurende onderstaande test geen geldige PS-ledcommando's.

Op laptop 2 in een **tweede PowerShell**:

```powershell
py .\return_probe.py
```

Dit stuurt uitsluitend begrensd UDP-testverkeer richting de PL-interface.
Het is een apart testprogramma; de gewone ontvanger verzendt niets.
Er wordt geen TCP-testverbinding op de PL-kabel gemaakt. Bij UDP is geen
antwoord voorzien.
Controleer op laptop 1 dat de led en SEQ ongewijzigd blijven, de TCP-server
bruikbaar blijft en TXSTATUS/SENT blijft oplopen. De ontvanger kan eigen
testbroadcasts als verkeerde bron tellen; dat is bij deze test normaal. Het script wijzigt geen
netwerkinstellingen en gebruikt uitsluitend het directe testsubnet.

Optioneel in Wireshark op laptop 2: filter `udp.port == 5002`. De reguliere
ontvangstframes moeten van 192.168.3.2 naar 192.168.3.255 gaan. Een normale NIC
kan Ethernet-FCS vóór capture verwijderen; de FCS is onafhankelijk in simulatie
gecontroleerd. Observeer geen toepassingsantwoord van de ontvanger.

## 8. Terugkoppeling en herstel

Stuur de ontvangen JSONL-log, adapter/linksnelheid, TCP-testuitvoer en de
resultaten van bovenstaande stappen terug. De fysieke laptop-2-tests blijven
openstaand totdat deze werkelijk zijn uitgevoerd.

Firewallregel verwijderen, administrator-PowerShell:

```powershell
Get-NetFirewallRule -DisplayName 'DataDiode UDP 5002' | Remove-NetFirewallRule
```

Herstel alleen de gekozen Ethernetadapter naar de eerder genoteerde IP/DNS-
instellingen. Terug naar de oude boarddemo: voer vanuit
`..\tcp_ps_pl_led_demo` het bestaande `scripts\run.ps1 program` uit.
