library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
library unisim;
use unisim.vcomponents.all;

-- Single-clock AXI4-Lite register slave. AW and W are buffered independently.
entity led_registers is
 generic(FIFO_DEPTH:positive:=256; HEARTBEAT_CYCLES:positive:=125000000; PHY_RESET_CYCLES:positive:=2500000; PHY_WAIT_CYCLES:positive:=12500000);
 port (
  s_axi_aclk : in std_logic;
  s_axi_aresetn : in std_logic;
  s_axi_awaddr : in std_logic_vector(5 downto 0);
  s_axi_awprot : in std_logic_vector(2 downto 0);
  s_axi_awvalid : in std_logic;
  s_axi_awready : out std_logic;
  s_axi_wdata : in std_logic_vector(31 downto 0);
  s_axi_wstrb : in std_logic_vector(3 downto 0);
  s_axi_wvalid : in std_logic;
  s_axi_wready : out std_logic;
  s_axi_bresp : out std_logic_vector(1 downto 0);
  s_axi_bvalid : out std_logic;
  s_axi_bready : in std_logic;
  s_axi_araddr : in std_logic_vector(5 downto 0);
  s_axi_arprot : in std_logic_vector(2 downto 0);
  s_axi_arvalid : in std_logic;
  s_axi_arready : out std_logic;
  s_axi_rdata : out std_logic_vector(31 downto 0);
  s_axi_rresp : out std_logic_vector(1 downto 0);
  s_axi_rvalid : out std_logic;
  s_axi_rready : in std_logic;
  eth_tx_clk,eth_tx_ctl,eth_reset_n,eth_mdc : out std_logic;
  eth_txd:out std_logic_vector(3 downto 0);
  eth_mdio:out std_logic;
  led_n : out std_logic
 );
 attribute X_INTERFACE_INFO : string;
 attribute X_INTERFACE_PARAMETER : string;
 attribute X_INTERFACE_INFO of s_axi_aclk : signal is "xilinx.com:signal:clock:1.0 s_axi_aclk CLK";
 attribute X_INTERFACE_PARAMETER of s_axi_aclk : signal is "ASSOCIATED_BUSIF s_axi, ASSOCIATED_RESET s_axi_aresetn";
 attribute X_INTERFACE_INFO of eth_tx_clk : signal is "xilinx.com:signal:clock:1.0 eth_tx_clk CLK";
 attribute X_INTERFACE_PARAMETER of eth_tx_clk : signal is "FREQ_HZ 125000000";
 attribute X_INTERFACE_INFO of s_axi_aresetn : signal is "xilinx.com:signal:reset:1.0 s_axi_aresetn RST";
 attribute X_INTERFACE_PARAMETER of s_axi_aresetn : signal is "POLARITY ACTIVE_LOW";
end;
architecture rtl of led_registers is
 signal have_aw,have_w,bv,rv : std_logic := '0';
 signal aw : std_logic_vector(5 downto 0);
 signal wd : std_logic_vector(31 downto 0);
 signal ws : std_logic_vector(3 downto 0);
 signal br,rr : std_logic_vector(1 downto 0) := "00";
 signal rd,command : std_logic_vector(31 downto 0) := (others=>'0');
 signal completed : unsigned(31 downto 0) := (others=>'0');
 signal led,busy : std_logic := '0';
 signal rst,enabled,phy_ready,mdio_data,mdio_oe,event_valid,event_ready:std_logic:='0';
 signal session:std_logic_vector(63 downto 0):=(others=>'0');
 signal queue_level,packet_count:std_logic_vector(31 downto 0);
 signal rejected,sent,errors:unsigned(31 downto 0):=(others=>'0');
 signal stream_data,tx_data:std_logic_vector(7 downto 0);
 signal stream_valid,stream_last,stream_ready,tx_en,tx_done,tx_error:std_logic;
 signal event_data,text_data:std_logic_vector(7 downto 0);
 signal event_out,event_end,event_take,text_out,text_end,text_take,text_busy:std_logic;
 signal text_word,text_commit,text_clear:std_logic:='0';
 signal text_sent:std_logic_vector(31 downto 0);
begin
 rst<=not s_axi_aresetn;
 -- Explicit physical output-only tri-state primitive, not an inferred internal tristate.
 mdio_output:OBUFT port map(I=>mdio_data,T=>not mdio_oe,O=>eth_mdio);
 phy:entity work.phy_tx_init generic map(PHY_RESET_CYCLES,PHY_WAIT_CYCLES)
  port map(s_axi_aclk,rst,eth_reset_n,eth_mdc,mdio_data,mdio_oe,phy_ready);
 source:entity work.message_source generic map(FIFO_DEPTH,HEARTBEAT_CYCLES)
  port map(s_axi_aclk,rst,enabled,session,event_valid,command(0),event_ready,
           queue_level,packet_count,event_data,event_out,event_end,event_take);
 text:entity work.text_source
  port map(s_axi_aclk,rst,enabled,session,wd,text_word,wd(10 downto 0),text_commit,text_clear,
           text_busy,text_sent,text_data,text_out,text_end,text_take);
 mux:entity work.tx_mux
  port map(s_axi_aclk,rst,event_data,event_out,event_end,event_take,text_data,text_out,text_end,text_take,
           stream_data,stream_valid,stream_last,stream_ready);
 transmitter:entity work.udp_tx port map(s_axi_aclk,rst,stream_data,stream_valid,stream_last,stream_ready,tx_data,tx_en,tx_done,tx_error);
 output_phy:entity work.rgmii_tx port map(s_axi_aclk,rst,tx_data,tx_en,eth_tx_clk,eth_txd,eth_tx_ctl);
 s_axi_awready <= not have_aw and not bv;
 s_axi_wready <= not have_w and not bv;
 s_axi_bvalid <= bv; s_axi_bresp <= br;
 s_axi_arready <= not rv;
 s_axi_rvalid <= rv; s_axi_rdata <= rd; s_axi_rresp <= rr;
 led_n <= not led;
 process(s_axi_aclk)
 begin
 if rising_edge(s_axi_aclk) then
  event_valid<='0';text_word<='0';text_commit<='0';text_clear<='0';
  if s_axi_aresetn='0' then
   have_aw<='0'; have_w<='0'; bv<='0'; rv<='0';
   enabled<='0';session<=(others=>'0');rejected<=(others=>'0');sent<=(others=>'0');errors<=(others=>'0');
   led<='0'; busy<='0'; completed<=(others=>'0'); command<=(others=>'0');
   br<="00"; rr<="00"; rd<=(others=>'0');
  else
   if tx_done='1' then sent<=sent+1;end if;
   if tx_error='1' then errors<=errors+1;end if;
   if bv='1' and s_axi_bready='1' then bv<='0'; end if;
   if rv='1' and s_axi_rready='1' then rv<='0'; end if;
   if s_axi_awvalid='1' and have_aw='0' and bv='0' then
    aw<=s_axi_awaddr; have_aw<='1';
   end if;
   if s_axi_wvalid='1' and have_w='0' and bv='0' then
    wd<=s_axi_wdata; ws<=s_axi_wstrb; have_w<='1';
   end if;
   -- Completion is separate from command acceptance by one clock cycle.
   if busy='1' then
    led<=command(0); completed<=completed+1; busy<='0';event_valid<='1';
   end if;
   if have_aw='1' and have_w='1' and bv='0' then
    have_aw<='0'; have_w<='0'; bv<='1'; br<="10";
    if aw="000100" and ws="1111" and wd(31 downto 1)=(31 downto 1=>'0') and busy='0' then
     br<="00";
     if event_ready='1' and phy_ready='1' then command<=wd;busy<='1';
     else rejected<=rejected+1;end if;
    -- wd keeps its value for the cycle after acceptance, when the text pulses are high.
    elsif aw="110100" and ws="1111" and enabled='1' then
     br<="00";text_word<='1';
    elsif aw="111000" and ws="1111" and enabled='1' and unsigned(wd)<=1024 then
     br<="00";
     if unsigned(wd)=0 then text_clear<='1';else text_commit<='1';end if;
    elsif ws="1111" and enabled='0' then
     case aw is
      when "011000" => session(31 downto 0)<=wd;br<="00";
      when "011100" => session(63 downto 32)<=wd;br<="00";
      when "100000" => if wd=x"00000001" and session/=x"0000000000000000" then enabled<='1';br<="00";end if;
      when others => null;
     end case;
    end if;
   end if;
   if s_axi_arvalid='1' and rv='0' then
    rv<='1'; rr<="00"; rd<=(others=>'0');
    case s_axi_araddr is
     when "000000" => rd<=x"00020000";
     when "000100" => rd<=command;
     when "001000" => rd(0)<=busy;rd(1)<=event_ready and phy_ready;rd(2)<=enabled;rd(3)<=phy_ready;
     when "001100" => rd(0)<=led;
     when "010000" => rd<=std_logic_vector(completed);
     when "010100" => rd<=std_logic_vector(rejected);
     when "011000" => rd<=session(31 downto 0);
     when "011100" => rd<=session(63 downto 32);
     when "100000" => rd(0)<=enabled;
     when "100100" => rd<=queue_level;
     when "101000" => rd<=std_logic_vector(sent);
     when "101100" => rd<=std_logic_vector(errors);
     when "110000" => rd<=packet_count;
     when "110100" => rd<=text_sent;
     when "111000" => rd(0)<=text_busy;rd(1)<=enabled and phy_ready and not text_busy;
     when others => rr<="10";
    end case;
   end if;
  end if;
 end if;
 end process;
end;
