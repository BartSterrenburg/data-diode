# Netwerk, protocol en registers

## Vaste adressen

| Verbinding | Waarde |
|---|---|
| Laptop 1 / PS ETH | 192.168.2.1 / 192.168.2.2, /24, TCP 5001 (commando's), 5003 (bestand), 5004 (tekst), 5005 (stroom) |
| PL bron | MAC 02:5A:37:03:00:02, IP 192.168.3.2 |
| Laptop 2 | 192.168.3.1/24, geen gateway/DNS op deze adapter |
| PL bestemming | MAC FF:FF:FF:FF:FF:FF, IP 192.168.3.255, UDP 5002 |
| UDP bronpoort | 5002 |

192.168.3.0/24 conflicteerde bij inspectie niet met laptop 1 (Wi-Fi 192.168.1.0/24,
PS 192.168.2.0/24, virtuele switch 172.29.176.0/20). Controleer laptop 2 apart.
Gebruik een rechtstreekse kabel, geen aansluiting op een algemeen netwerk.
Broadcast voorkomt afhankelijkheid van ARP, bestemmings-MAC of retourverkeer.
Geen DHCP, ARP, ICMP/ping, IPv6, VLAN of TCP op PL ETH.

IPv4-header 20 bytes, TTL 64, DF=1, identificatie=0. UDP-checksum wordt altijd
berekend (berekende nul wordt FFFF). Ethernet bevat preamble/SFD, padding indien
nodig, FCS en minstens 12 byteperioden interframe gap. De algemene UDP-zender
accepteert 1–1472 bytes; grotere input wordt tot `last` weggegooid met foutpuls.
De ledproducent levert exact 33 bytes per datagram, de tekstproducent 33 tot 1056.

## DIOD versie 1 (network byte order / big endian)

| Offset | Bytes | Betekenis |
|---|---:|---|
| 0 | 4 | ASCII DIOD |
| 4 | 1 | Versie 1 |
| 5 | 1 | Type 1=event, 2=status, 6=tekst |
| 6 | 2 | Payloadlengte: 1 bij event/status, 1 tot 1024 bij tekst |
| 8 | 8 | Niet-nul sessie-ID |
| 16 | 4 | Datagramvolgnummer, start 0, modulo 2^32 |
| 20 | 8 | Lokale ticks bij selectie voor verzending, 125 miljoen/s |
| 28 | 4 | Volgnummer van geaccepteerd ledcommando, start 1 |
| 32 | 1 | Binaire waarde 00 of 01, geen ASCII |

Een event hoort bij één geaccepteerd commando, ook bij herhaling van dezelfde
waarde. Een status beschrijft de laatste lokaal verwerkte toestand. Status heeft
voorrang op wachtende events en kan dus een nieuwere toestand bevatten dan een
later verzonden event. De ontvanger telt alle pakketten, maar laat oudere
eventvolgnummers de weergegeven toestand niet terugzetten.

Ticks zijn geen wandklok en meten niet het aankomstmoment van het TCP-commando.
De sessie-ID wordt bij JTAG-programmeren uit de hosttijd in microseconden gemaakt,
vóór het starten van de ARM. Dit is een praktische sessiemarkering, geen
cryptografische identiteit; een teruggezette hostklok kan een ID herhalen.
Een systeemreset wist sessie, wachtrij, led en tellers. Opnieuw initialiseren
via `program` is verplicht; zonder sessie blijven commando's geweigerd.

De ontvanger detecteert gaten vanaf zijn eerste ontvangen pakket; vóór dat punt
kan hij geen verlies bepalen. Late pakketten blijven een gatindicatie, geen
bewijs van permanent verlies. Duplicaten worden in een venster van 4096 IDs
herkend; maximaal 16 vorige sessies worden onthouden. Beide zijn begrensd.
De modulovergelijking veronderstelt minder dan 2^31 pakketten tussen waarnemingen.

## Tekst (type 6)

Een tekstdatagram heeft dezelfde 32-byte kop, gevolgd door 1 tot 1024 bytes
payload. Het veld op offset 28 is nul. Het volgnummer op offset 16 is een eigen
teller voor tekst, start 0, los van de teller van events en status. De ontvanger
volgt tekst daarom apart en telt gaten per teller.

TCP 5004 maakt van elke regel een datagram, inclusief de afsluitende newline.
Een regel langer dan 1024 bytes vervalt in zijn geheel, de byte na zijn newline
begint een nieuw bericht. Een onvolledige regel vervalt bij verbreken. TCP 5005
knipt een bytestroom in blokken van 940 bytes (vijf MPEG-TS-pakketten) en stuurt
het restant bij verbreken. Beide poorten gebruiken type 6, de ontvanger kan ze
niet onderscheiden. Er is één verbinding per poort en er gaat geen antwoord
terug naar de verzender. Status heeft voorrang op tekst, per heel datagram.

## Registers vanaf 0x40000000

Alle registers 32-bit, byteadressen. Writes volledig WSTRB=1111.

| Offset | Naam | Gedrag |
|---|---|---|
| 00 | VERSION | 00020000, alleen lezen |
| 04 | COMMAND | Schrijf 0/1; lees laatst geaccepteerde waarde |
| 08 | STATUS | bit0 busy, bit1 acceptatie mogelijk, bit2 enabled, bit3 lokale PHY-init klaar |
| 0C | LED | bit0 toestand |
| 10 | COMPLETED | Aantal geaccepteerde/verwerkte commando's |
| 14 | REJECTED | Geldige registercommando's geweigerd wegens volle/niet-gereed keten |
| 18/1C | SESSION_LO/HI | Alleen schrijfbaar vóór ENABLE |
| 20 | ENABLE | Schrijf 1 na niet-nul sessie, vergrendelt sessie tot reset |
| 24 | QUEUE | Wachtende events; exclusief geselecteerd bericht en UDP-frame |
| 28 | SENT | Lokaal volledig uitgezonden frames, geen bewijs van fysieke aflevering |
| 2C | TX_ERRORS | Overlange algemene transportinput; hoort bij ledproducent 0 te blijven |
| 30 | PACKETS | Aan UDP-zender aangeleverde datagrammen |
| 34 | TEXT_DATA / TEXT_SENT | Schrijf vier tekstbytes, eerste byte in bits 31..24; lees aantal verzonden tekstdatagrammen |
| 38 | TEXT_CTRL | Schrijf lengte 1..1024 om te verzenden, 0 om de buffer te wissen; lees bit0 bezig, bit1 gereed |

TEXT_DATA en TEXT_CTRL zijn alleen schrijfbaar na ENABLE, anders SLVERR. Woorden
die tijdens het verzenden binnenkomen worden genegeerd. De software wacht daarom
op bit1 van TEXT_CTRL voor zij schrijft, met een timeout van 10 ms.

Onbekende/ongeldige writes geven AXI SLVERR; een vol/niet-gereed eventpad geeft
AXI OKAY plus REJECTED+1 en voert de ledwijziging niet uit. Zo veroorzaakt normale
overbelasting geen ARM-busabort. De software controleert vooraf STATUS en daarna
COMPLETED/REJECTED. Vooraf geweigerde TCP-commando's verhogen REJECTED niet; de
client krijgt wel een expliciete fout. COMPLETED loopt bij acceptatie op, niet
pas bij ontvangst of fysieke verzending.

De bestaande softwaretimeout is 10 ms bij terugkerende registertoegang. Een
volledig vastgelopen AXI-bus kan de processor op een toegang blokkeren; deze
softwaretimeout is geen hardware-buswatchdog. Zo'n foutinjectie is niet getest.

Bij kabelverlies blijft SENT oplopen en events worden niet bewaard voor later.
Na herstel hervatten nieuwe frames vanzelf zodra de PHY weer link heeft; een
statusbericht herstelt de weergave, verloren events worden niet opnieuw gestuurd.
Volle FIFO: nieuw commando weigeren, eerdere events blijven intact. Status-ticks
worden samengevoegd tot maximaal één wachtende status, geen onbeperkte backlog.
