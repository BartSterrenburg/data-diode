# Data-diodeprototype: TCP via PS, UDP via PL

Deze afzonderlijke uitbreiding bewaart de bestaande demo in `../tcp_ps_pl_led_demo`.
Start met **LAPTOP2_HANDLEIDING.md** voor aansluiting, ontvangst en fysieke tests.
De status van werkelijk uitgevoerde controles staat in **VALIDATION.md**.

Route: laptop 1 → PS ETH/TCP → ARM/lwIP → AXI → gebeurteniswachtrij →
UDP/IPv4/Ethernet-zender in VHDL → PL ETH → laptop 2.

De FPGA heeft geen PL-Ethernet-RX-poorten of RX-klok. MDIO wordt uitsluitend
geschreven; geen managementstatus wordt gelezen. Dit blokkeert het digitale
netwerkretourpad in deze bitstream. Het is geen fysiek eenrichtingsmedium,
gecertificeerde scheiding of bescherming tegen herprogrammeren van de FPGA.
Zie **ARCHITECTURE.md**.

## Bouwen en laden

Windows, Vivado/Vitis 2026.1 in `C:\AMDDesignTools\2026.1`, Python 3, Z7-Nano
XC7Z020-2CLG400 REV3.0 met eerder bevestigde R21-pincompatibiliteit.
Voer vanuit deze projectmap uit:

```powershell
.\scripts\run.ps1 simulation
python .\scripts\check_frames.py
python -m unittest discover -s .\receiver -p test_protocol.py -v
.\scripts\run.ps1 hardware
.\scripts\run.ps1 software
.\scripts\run.ps1 program
python .\client.py
```

Hardware produceert `release/tcp_led.bit`, `tcp_led.xsa` en `ps7_init.tcl`;
software produceert `release/tcp_led.elf`. Bestandsnamen zijn behouden voor
compatibiliteit van de scripts, maar gebruik uitsluitend de bestanden uit
**deze** projectmap samen. Het FPGA-versienummer is `00020000`.

De programmeerstap reset het systeem, laadt via JTAG, initialiseert PS en een
nieuwe sessie-ID en start de ARM. Dit schrijft geen flash/SD. Na stroomverlies
opnieuw programmeren. Alleen de ELF opnieuw starten initialiseert geen nieuwe
FPGA-sessie. Gebruik voor een volledige herstart steeds `run.ps1 program`.

Bij opstartproblemen, met USB-JTAG aangesloten:

```powershell
& 'C:\AMDDesignTools\2026.1\Vitis\bin\xsdb.bat' .\scripts\diagnose.tcl
```

Dit pauzeert de ARM kort, leest de lokale diagnose/registers en hervat hem.
Stage 5 betekent dat de TCP-server draait. FPGA-statusbit 3 betekent uitsluitend
dat PHY-configuratiewrites voltooid zijn; er is bewust geen PL-linkstatusuitlezing.

Vitis gebruikt de vrije stationsletter U: als korte alias naar deze projectmap.
Bij een gewijzigde PS-/peripheralbeschrijving moet het softwareplatform opnieuw
worden opgebouwd. Het script vergelijkt de HWH/PS-init-inhoud van de XSA; een
wijziging uitsluitend aan de ingebedde bitstream vereist geen nieuw BSP. Bouwmappen
bevatten tijdelijke bestanden, de werkende oude demo is de terugvaloptie.

## Gebruik

- `LED 0` / `LED 1`: led schakelen en afzonderlijk event in de verzendketen opnemen.
- `STATUS`: bestaande ledstatus, verwerkingsteller en versie.
- `TXSTATUS`: FIFO-bezetting, lokaal verzonden frames en FPGA-weigeringen.
- `OK LED ...`: lokale verwerking, **geen ontvangstbevestiging van laptop 2**.
- `ERR FPGA_QUEUE_NOT_READY`: FIFO vol of zender nog niet geïnitialiseerd;
  commando niet uitgevoerd. De client kan later opnieuw proberen.

Iedere seconde volgt een statusbericht. Als de ontvanger later start, toont die
daardoor de huidige toestand. Er wordt nooit op een antwoord van laptop 2 gewacht.

## Indeling

| Onderdeel | Functie |
|---|---|
| software/tcp_server.c | Bestaande begrensde TCP-regelverwerking |
| software/command.c, fpga.c | Commando's en registertoegang |
| rtl/led_registers.vhd | AXI, lokale ledstatus, sessie en diagnostiek |
| rtl/message_source.vhd | 256 events, statusberichten, versie/volgnummers |
| rtl/udp_tx.vhd | Algemeen byte-streamtransport voor 1–1472 payloadbytes |
| rtl/rgmii_tx.vhd | DDR-uitgang naar PHY, 125 MHz |
| rtl/phy_tx_init.vhd | Alleen vaste MDIO-schrijfacties |
| receiver/protocol.py | Protocolvalidatie en ontvangststatistieken |
| receiver/receiver.py | Windows GUI of console, geen verzendcode |

Nog geen video, authenticatie of gegarandeerde gigabitdoorvoer. De eerste
PHY-implementatie vereist **1-Gbit/s full duplex** aan laptop 2; 10/100 is niet
ondersteund. De gebruiker controleert dat vóór de praktijktest.
