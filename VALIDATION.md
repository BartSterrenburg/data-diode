# Validatie â€” 19 november 2026

Platform: Z7-Nano REV3.0, XC7Z020-2CLG400, Vivado/Vitis 2026.1, Windows.
Dit rapport onderscheidt lokale controles van de nog door de gebruiker uit te
voeren tests met laptop 2. De oorspronkelijke demo is behouden. Het board draait nu de nieuwe firmware,
met ledtoestand 0 en SEQ=2 na de laatste lokale test. Dit is tijdelijk via JTAG;
flash/SD en laptopnetwerkinstellingen zijn niet gewijzigd.

## Uitgevoerde controles

| Controle | Resultaat / bewijs |
|---|---|
| UDP-RTL-simulatie | PASS: payloads 1, 33, 1472, 2 en 17 bytes; pauzes in invoer; 1473 bytes geweigerd; reset wist gedeeltelijk bericht |
| Berichtproducent | PASS: identieke commando's afzonderlijk, FIFO-vol, stabiele ready/valid-backpressure, heartbeat, reset |
| AXI + RGMII-integratie | PASS: beide ledwaarden, tellers, gescheiden AW/W, vastgehouden AXI-responses, ongeldige/partiÃ«le writes, sessievergrendeling, reset |
| Overbelasting AXI | PASS: met FIFO-diepte 2 zijn 6 van 100 snelle commando's geaccepteerd en 94 expliciet geweigerd; precies 6 frames uitgezonden, FIFO daarna leeg |
| Onafhankelijke framecontrole | PASS: Python/zlib valideert 5 algemene UDP-frames en 28 volledige RGMII-frames, IPv4/UDP-checksums, Ethernet-FCS, padding, volgorde en led-events |
| PHY-configuratie | PASS in simulatie: acht Clause-22-writes naar PHY 1; geen read-opcodes |
| Ontvangerprotocol | PASS: vier Python-tests voor ongeldige invoer, gaten, duplicaten, late data, sessiewissel, wraparound en status vÃ³Ã³r oudere wachtrijevents |
| Windows UDP-loopback | PASS: echte UDP-socketontvangst, duplicaat, herstart en ongeldig pakket; geen retourdatagram ontvangen |
| Windows GUI | Start/afsluiten met Tkinter gedurende Ã©Ã©n seconde geslaagd; fysieke ledweergave nog te bevestigen op laptop 2 |
| JTAG-inventaris | APU, twee ARM Cortex-A9-cores en xc7z020 gedetecteerd |

Bewijs: `reports/simulation.log`, `reports/frame_checks.log`,
`reports/receiver_tests.log`, `reports/receiver_socket.log`.
Ruwe simulatieframes staan ook onder `build/sim/.../xsim` en worden door
`scripts/check_frames.py` onafhankelijk gecontroleerd. De testscript-exitcode
alleen is niet voldoende: het Vivado-script eist per test een PASS-marker en
weigert simulatorlogs met een assertion-failure.

## Hardwarebouw en lokale boardtests

| Controle | Resultaat / bewijs |
|---|---|
| Synthese en implementatie | PASS; definitieve implementatie in reports/implementation.log; finale bitstream-export met UNUSEDPIN=Pullnone in reports/final_export.log, BUILD_PASS |
| Timing | WNS +0,094 ns; WHS +0,060 ns; nul falende setup/hold-eindpunten; reports/timing.rpt |
| DRC | Geen overtredingen; reports/drc.rpt |
| Interne timingdekking | Geen ongeklokte registers of onbegrensde interne eindpunten; led/PHY-reset expliciet uitgezonderd, TX-klok als klokuitgang gemodelleerd |
| Gebruik | 4818 LUTs, 9774 registers, 0 BRAM-tiles; reports/utilization.rpt |
| Digitale isolatie | PASS op geïmplementeerde netlist: geen PL RX-poorten/pads; MDIO is één OBUFT zonder inputloads; reports/isolation.rpt |
| Bitstream/XSA/PS-init | Gegenereerd in release/ |
| ARM-software | PASS; ELF gebouwd; reports/software_build.log, SOFTWARE_BUILD_PASS |
| JTAG-programmeren | Twee volledige systeemreset/programmeer/start-cycli geslaagd, nieuwe sessie per cyclus; reports/program_first.log en program.log |
| TCP / ledregisters op board | PASS: 0/1, ongeldige invoer, CRLF, gesplitste en gebundelde regels, reconnect, tweede client geweigerd |
| Herhaalde commando's | 100 gelijke LED 1-commando's afzonderlijk verwerkt |
| Burst op board | 3000 commando's geaccepteerd, nul weigeringen, COMPLETED exact +3000; reports/hardware_tests.log |
| Lokale verzending | SENT loopt door zonder ontvanger-ACK; FIFO leeg, TX_ERRORS=0; geen bewijs van ontvangst op laptop 2 |
| Herstart op board | PASS: nieuwe sessie-ID, LED=0 en SEQ=0; daarna LED 1/0 correct; reports/restart.json |
| Onafhankelijke JTAG-controle | ARM stage 5, FPGA-versie 00020000, enabled/init gereed, QUEUE=0, TX_ERRORS=0; reports/diagnose_final.log |
| XSA-consistentie | Ingebedde bitstream gelijk aan release-bitstream; HWH/PS-init gelijk aan de gebruikte software-hardwarebeschrijving |

De finale implementatierun meldt nul critical warnings en nul errors. De
IP-verpakking bij de eerdere synthese gaf een metadatawaarschuwing over de
outputklokfrequentie; de werkelijke klok en uitgangstiming zijn expliciet
gecontroleerd op 125 MHz. De AMD-BSP/FSBL-bouw bevat vendorwaarschuwingen (gegenereerde initializers,
ongebruikte parameter, bridgeif/sys_timeout en pointerconversie); de eigen
applicatie compileert zonder waarschuwingen. Het bouwscript voegt lwIP expliciet
toe bij een verse workspace en eist een succesmarker omdat de Vitis-launcher
niet iedere Python-exceptie als procesfout retourneert.

Methodology noemt twee klokbeschrijvingen op één
fysieke TX-klokpoort (forwarded klok en virtuele meetklok). Deze hebben geen
afzonderlijke registerdomeinen en zijn bewust aan dezelfde bron gerelateerd.

Tijdens ontwikkeling zijn gereserveerde VHDL-namen gecorrigeerd, is de
simulatiewachttijd afgestemd op alle acht MDIO-frames en is een afgeleide
tri-state vervangen door een expliciete OBUFT. Een eerste extra strak
uitgangsbudget (+/-0,3 ns) faalde; de definitieve constraint gebruikt de
+/-0,5 ns bron-skewgrens uit tabel 60. Dit is geen bewijs van gemeten PCB- of
PHY-timingmarge; die externe kwalificatie blijft open. Oudere bouwlogs kunnen
deze tussenstappen bevatten; de definitieve resultaten staan hierboven.

Een JTAG-systeemreset is geen fysieke spanningscyclus. De zichtbare ledwerking
wordt niet optisch gemeten; de registerstatus is gecontroleerd.

## Nog niet fysiek getest met laptop 2

- Linksnelheid/adapter van laptop 2 en werkelijk ontvangen PL-UDP-pakketten.
- Visuele overeenkomst van de led en de indicator op laptop 2.
- Kabel verwijderen/herplaatsen, later starten ontvanger, boardherstart met
  actieve ontvanger, tien minuten duurtest.
- Retourverkeer aanbieden via de PL-kabel en gelijktijdig controleren dat PS
  bereikbaar blijft en led/commandoverwerking niet verandert.
- PCB-skew, RGMII-signaalintegriteit, temperatuur-/spanningsmarges.
- Geen fysieke eenrichtingsgarantie, securitycertificering, authenticatie,
  video of gigabit-nuttigedoorvoermeting.

Voer hiervoor **LAPTOP2_HANDLEIDING.md** uit. Een stijgende SENT-teller of een
TCP-OK is geen vervanging voor daadwerkelijk waargenomen ontvangst.
