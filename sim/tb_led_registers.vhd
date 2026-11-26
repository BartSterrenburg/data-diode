library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
use std.textio.all;
entity tb_led_registers is end;
architecture test of tb_led_registers is
 signal clk:std_logic:='0';
 signal resetn,av,ar, wv,wr,bv,br,rv,rr,rvalid,rready,led:std_logic:='0';
 signal aa,ra:std_logic_vector(5 downto 0):=(others=>'0');
 signal wd,rd:std_logic_vector(31 downto 0):=(others=>'0');
 signal ws:std_logic_vector(3 downto 0):="1111";
 signal bp,rp:std_logic_vector(1 downto 0);
 signal txclk,txctl,phyreset,mdc,mdio:std_logic;
 signal txd:std_logic_vector(3 downto 0);
begin
 clk<=not clk after 4 ns;
 dut:entity work.led_registers generic map(256,12500,2,2) port map(clk,resetn,aa,"000",av,ar,wd,ws,wv,wr,bp,bv,br,ra,"000",rv,rr,rd,rp,rvalid,rready,txclk,txctl,phyreset,mdc,txd,mdio,led);
 process
 procedure tick is begin wait until rising_edge(clk);wait for 1 ns;end;
 procedure write_reg(addr:natural;value:natural;data_first:boolean:=false;strobes:std_logic_vector(3 downto 0):="1111";response:std_logic_vector(1 downto 0):="00") is
 begin
  aa<=std_logic_vector(to_unsigned(addr,6));wd<=std_logic_vector(to_unsigned(value,32));ws<=strobes;
  if data_first then
   wv<='1';tick;wv<='0';tick;tick;av<='1';tick;av<='0';
  else
   av<='1';tick;av<='0';tick;tick;wv<='1';tick;wv<='0';
  end if;
  while bv/='1' loop tick;end loop;
  assert bp=response report "wrong write response" severity failure;
  tick;tick;assert bv='1' report "lost B response under stall" severity failure;
  br<='1';tick;br<='0';tick;
 end;
 procedure read_reg(addr:natural;expected:natural;response:std_logic_vector(1 downto 0):="00") is
 variable saved:std_logic_vector(31 downto 0);
 begin
  ra<=std_logic_vector(to_unsigned(addr,6));rv<='1';tick;rv<='0';
  while rvalid/='1' loop tick;end loop;
  assert unsigned(rd)=expected and rp=response report "read mismatch at "&integer'image(addr) severity failure;
  saved:=rd;tick;tick;
  assert rvalid='1' and rd=saved report "read response changed under stall" severity failure;
  rready<='1';tick;rready<='0';tick;
 end;
 begin
 tick;tick;assert led='1' severity failure;resetn<='1';tick;
 read_reg(0,131072);read_reg(12,0);read_reg(16,0);
 write_reg(4,1);read_reg(20,1);read_reg(16,0); -- disabled: explicit rejection
 write_reg(24,12345);write_reg(28,1);write_reg(32,1);
 wait for 600 us;read_reg(8,14);
 write_reg(24,99,false,"1111","10"); -- session locked
 read_reg(24,12345);
 write_reg(4,1);assert led='0' severity failure;read_reg(12,1);read_reg(16,1);
 write_reg(4,0,true);assert led='1' severity failure;read_reg(12,0);read_reg(16,2);
 write_reg(4,1,false,"0001","10");read_reg(16,2);
 write_reg(4,2,false,"1111","10");read_reg(16,2);
 write_reg(0,1,false,"1111","10");read_reg(0,131072);
 read_reg(60,0,"10");
 for n in 1 to 20 loop write_reg(4,n mod 2,n mod 2=0);end loop;
 read_reg(16,22);
 wait for 50 us;
 -- Reset while one half of a write is pending; it must never execute afterwards.
 av<='1';aa<="000100";tick;av<='0';resetn<='0';tick;resetn<='1';tick;
 read_reg(16,0);read_reg(12,0);assert led='1' severity failure;
 report "AXI_SIM_PASS: reset, LED, sequence, AW/W skew, backpressure, invalid accesses" severity note;
 stop;
 end process;
 process
 file output:text open write_mode is "rgmii_frames.hex";
 variable ln:line;variable low:std_logic_vector(3 downto 0);variable ctl,previous:std_logic:='0';
 variable idle:natural:=100;
 begin
 loop
  wait until rising_edge(txclk);wait for 1 ns;
  low:=txd;ctl:=txctl;
  wait until falling_edge(txclk);wait for 1 ns;
  assert txctl=ctl report "RGMII control edges disagree" severity failure;
  if ctl='1' then
   if previous='0' then assert idle>=12 report "IFG too short" severity failure;end if;
   hwrite(ln,txd & low);write(ln,string'(" "));idle:=0;
  else
   idle:=idle+1;
   if previous='1' then writeline(output,ln);end if;
  end if;
  previous:=ctl;
 end loop;
 end process;
 process
 file output:text open write_mode is "mdio_writes.hex";
 variable ln:line;variable bits:std_logic_vector(63 downto 0);variable pos:natural:=0;
 begin
 loop
  wait until rising_edge(mdc);
  assert mdio='0' or mdio='1' report "MDIO not driven at capture" severity failure;
  bits:=bits(62 downto 0)&mdio;
  if pos=63 then hwrite(ln,bits);writeline(output,ln);pos:=0;else pos:=pos+1;end if;
 end loop;
 end process;
 process begin wait for 1 ms;assert false report "simulation timeout" severity failure;end process;
end;
