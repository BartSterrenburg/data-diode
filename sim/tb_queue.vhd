library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
use std.textio.all;
entity tb_queue is end;
architecture test of tb_queue is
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
 dut:entity work.led_registers generic map(2,125000000,2,2) port map(clk,resetn,aa,"000",av,ar,wd,ws,wv,wr,bp,bv,br,ra,"000",rv,rr,rd,rp,rvalid,rready,txclk,txctl,phyreset,mdc,txd,mdio,led);
 process
 procedure tick is begin wait until rising_edge(clk);wait for 1 ns;end;
 procedure write_reg(addr:natural;value:natural) is
 begin
  aa<=std_logic_vector(to_unsigned(addr,6));wd<=std_logic_vector(to_unsigned(value,32));
  av<='1';wv<='1';tick;av<='0';wv<='0';
  while bv/='1' loop tick;end loop;
  assert bp="00" report "overflow must not SLVERR" severity failure;
  br<='1';tick;br<='0';tick;
 end;
 procedure read_reg(addr:natural;variable result:out natural) is
 begin
  ra<=std_logic_vector(to_unsigned(addr,6));rv<='1';tick;rv<='0';
  while rvalid/='1' loop tick;end loop;
  assert rp="00" severity failure;result:=to_integer(unsigned(rd));
  rready<='1';tick;rready<='0';tick;
 end;
 variable completed,rejected,sent:natural;
 begin
  tick;tick;resetn<='1';tick;
  write_reg(24,12345);write_reg(28,1);write_reg(32,1);
  wait for 600 us;
  for i in 0 to 99 loop write_reg(4,i mod 2);end loop;
  read_reg(16,completed);read_reg(20,rejected);
  assert completed>0 and rejected>0 and completed+rejected=100 report "queue accounting wrong" severity failure;
  wait for 100 us;
  read_reg(40,sent);assert sent=completed report "accepted events lost" severity failure;
  read_reg(36,sent);assert sent=0 report "queue not drained" severity failure;
  read_reg(44,sent);assert sent=0 report "unexpected transport error" severity failure;
  report "QUEUE_SIM_PASS: accepted="&integer'image(completed)&" rejected="&integer'image(rejected);stop;
 end process;
 process begin wait for 1 ms;assert false report "timeout" severity failure;end process;
end;
