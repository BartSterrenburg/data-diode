library ieee;
use ieee.std_logic_1164.all;
library unisim;
use unisim.vcomponents.all;
entity rgmii_tx is
 port(clk,rst:in std_logic;data:in std_logic_vector(7 downto 0);en:in std_logic;
      tx_clk:out std_logic;txd:out std_logic_vector(3 downto 0);tx_ctl:out std_logic);
end;
architecture rtl of rgmii_tx is
begin
 -- PHY TX-delay strap supplies the sampling phase; do not also shift TXC.
 forward_clock:ODDR generic map(DDR_CLK_EDGE=>"SAME_EDGE")
 port map(C=>clk,CE=>'1',D1=>'1',D2=>'0',R=>'0',S=>'0',Q=>tx_clk);
 lanes:for i in 0 to 3 generate
  output_data:ODDR generic map(DDR_CLK_EDGE=>"SAME_EDGE")
  port map(C=>clk,CE=>'1',D1=>data(i),D2=>data(i+4),R=>rst,S=>'0',Q=>txd(i));
 end generate;
 output_control:ODDR generic map(DDR_CLK_EDGE=>"SAME_EDGE")
 port map(C=>clk,CE=>'1',D1=>en,D2=>en,R=>rst,S=>'0',Q=>tx_ctl);
end;
