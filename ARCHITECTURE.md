# Architectuur en grens van de garantie

## Datapad

```
Laptop 1 <-- TCP --> PS GEM0 / ARM lwIP
                          |
                    AXI4-Lite (125 MHz)
                          |
                lokale registers + led D3
                          |
              FIFO: 256 {waarde, eventnummer}
                          |
                berichtproducent + statusklok
                          |
              begrensde byte-stream met ready/valid/last
                          |
                UDP/IP-header + checksum + FCS
                          |
                 RGMII TX ODDR (125 MHz)
                          |
                      RTL8211F ---- koper ---- laptop 2

PL PHY RXD/RXCTL/RXC/interrupt: geen poorten, geen ontvanger
MDIO: uitsluitend vaste writes; geen ingang in besturingslogica
```

Alle nieuwe logica gebruikt dezelfde PS FCLK0 van 125 MHz als AXI. Er is geen
klokdomeinovergang in het nieuwe datapad. Ongebruikte FPGA-pinnen krijgen
`UNUSEDPIN=Pullnone`, zodat interne pullweerstanden de PHY-straps niet belasten. AXI-reset is de gesynchroniseerde
uitgang van proc_sys_reset; reset wist de wachtrij en sessie. RGMII-klok blijft
lopen tijdens PHY-reset. Het board gebruikt volgens de eerder onderzochte
R21-straps de interne TX-klokvertraging van de PHY; de FPGA voegt daarom geen
tweede 90-gradenverschuiving toe.

De TX-data wordt door ODDR op beide flanken uitgestuurd. Timingconstraints
begrenzen klok/data-skew aan de FPGA-pinnen tot +/-0,5 ns, de bron-skewgrens
TskewT uit Realtek datasheet rev1.4 tabel 60. De virtuele captureklok op +2 ns
met 1,5 ns setup/holdbudget modelleert deze grens; Vivado telt daarbij ook de
klokonzekerheid mee. Deze virtuele klok is geen extra fysieke klok.

Dit model veronderstelt de gedocumenteerde interne TX-delay van de PHY. De
PCB-skew komt daar nog bij en is niet gemeten. Bij de nominale interne delay
van 2 ns laat de bron-skewgrens ruimte ten opzichte van de 1 ns receiver
setup/hold-eis; daadwerkelijke trace-skew, PHY-delayvariatie en signaalintegriteit
moeten in een hardwarekwalificatie worden beoordeeld. Er wordt geen extra
gegarandeerde PCB-marge of volledige externe timingkwalificatie geclaimd.

## Retourpaden

| Mogelijk pad | Implementatie / beperking |
|---|---|
| RGMII RX-data/control/clock | Niet gedeclareerd als top-level pin, geen IBUF of fan-out naar logica |
| MDIO-registerreads | Niet geïmplementeerd; vaste write-only sequencer, tri-state output |
| PHY link/status/interrupt | Geen uitlezing en geen gekoppelde interrupt |
| Ethernet PAUSE, ARP, ICMP of UDP-invoer | Geen ontvangst-MAC/parser; kan FIFO/ARM niet aansturen |
| AXI-status naar ARM | Uitsluitend lokale tellers, led, FIFO en vaste initsequentie; geen PHY-feedback |
| Klok | PS FCLK; geen PHY RXC als klokbron |
| PHY-reset | Alleen FPGA naar PHY, vaste lokale timing |
| PS DDR en configuratie | Blijven gedeeld/door ARM beheerd; geen bewezen onafhankelijke security boundary |

Het implementatiescript controleert alle top-level PL-poorten en toegewezen
RX-padlocaties, en faalt als MDIO een inputload heeft. Het rapport noemt de
uitgezonderde DDR/FIXED_IO-poorten expliciet: die behoren bij de bestaande PS.
Dit is een controle op digitale connectiviteit van deze implementatie.

Een gecompromitteerde ARM of JTAG-gebruiker kan de FPGA herconfigureren.
Secure boot, configuratievergrendeling, debuggerbeperking en authenticatie zijn
buiten deze fase. De safe-side laptop kan de fysieke koperlink beïnvloeden,
bijvoorbeeld door loskoppelen of autonegotiation. Het ontwerp leest die toestand
niet terug. Gedeelde voeding, elektromagnetische/analoge effecten en andere
verborgen kanalen worden niet door deze digitale controle bewezen uitgesloten.

## PHY-initialisatie

Na 20 ms reset en 100 ms wachttijd: MDIO Clause 22, PHY-adres 1, standaardpagina,
alleen 1000BASE-T full duplex adverteren, EEE uit, autonegotiation opnieuw starten.
MDC heeft 63 klokcycli per halve periode: circa 0,992 MHz. Advertenties bevatten
geen PAUSE-ondersteuning. Ready betekent alleen dat de vaste writes zijn
uitgestuurd; het is **geen linkdetectie**. De sessie en lokale PHY-init moeten
gereed zijn voordat ledcommando's worden geaccepteerd.

## Wat nodig is voor een fysieke diode

Deze koper-PHY's hebben een tweerichtings elektrisch pad en gebruiken
tweerichtingscommunicatie voor het opbouwen van de gigabitlink. Een bitstream
kan de koperverbinding niet fysiek eenrichtingsverkeer maken.

Een volgende hardwarefase zou de beveiligingsgrens tussen twee afzonderlijke
eindpunten moeten leggen met een uitsluitend zendend circuit aan de bron en
uitsluitend ontvangend circuit aan de bestemming, bijvoorbeeld een enkelvoudig
optisch kanaal zonder retourzender. Eventuele koper-Ethernetinterfaces blijven
dan aan weerszijden als lokale interfaces. Ook configuratie, beheer, voeding en
andere verbindingen over die grens moeten worden beoordeeld. Simpelweg een ader
of aderpaar uit een gigabitkabel verwijderen levert deze eigenschap niet op.

## Verder uitbreiden

De UDP-zender kent geen ledcommando: hij verwerkt begrensde datagrammen tot
1472 bytes. De huidige berichtproducent en AXI-registers zijn gespecialiseerd
voor events/status. Voor nieuwe payloadtypen kunnen producent en PS-PL-ingang
worden uitgebreid zonder de Ethernet/UDP-uitgang te herschrijven. Bulkdata zal
een blokinterface of DMA, dimensionering van buffers en expliciet verliesbeleid
vereisen. Dat is nu niet geïmplementeerd en er is geen videoprestatieclaim.

## Bronnen

- MicroPhase Z7-Nano-handleiding: https://github.com/MicroPhase/fpga-docs/blob/master/source/DEV_BOARD/Z7-NANO/Z7-NANO_Reference_Manual.md
- Lokale bordschemabeoordelingen: `reference/PS_BOARD_REVIEW.md`, `reference/PL_BOARD_REVIEW.md`.
- Realtek RTL8211F rev1.4, met name tabel 59/60 en hoofdstuk 7.12: https://www.sun-flytech.com/images/pdf/2020060384c09.pdf
- UDP-checksum: https://www.rfc-editor.org/rfc/rfc768
- IPv4: https://www.rfc-editor.org/rfc/rfc791

De bijgevoegde opdracht-PDF is achtergrond; authenticatie/licenties en
gegarandeerde 1-Gb/s nuttige doorvoer zijn uitdrukkelijk uitgesteld.
