library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use std.env.all;
entity tb_udp_tx is end;
architecture test of tb_udp_tx is
 signal clk:std_logic:='0';signal rst:std_logic:='1';
 signal d,q:std_logic_vector(7 downto 0):=(others=>'0');
 signal v,l,r,en,done,err:std_logic:='0';
 signal errors:natural:=0;
begin
 clk<=not clk after 4 ns;
 dut:entity work.udp_tx port map(clk,rst,d,v,l,r,q,en,done,err);
 process(clk)
 file output:text open write_mode is "udp_frames.hex";
 variable ln:line;variable previous:std_logic:='0';
 begin
 if rising_edge(clk) then
  if en='1' then hwrite(ln,q);write(ln,string'(" "));
  elsif previous='1' then writeline(output,ln);end if;
  previous:=en;
  if err='1' then errors<=errors+1;end if;
 end if;
 end process;
 process
 procedure tick is begin wait until rising_edge(clk);wait for 1 ns;end;
 procedure packet(n:natural;pause_input:boolean:=false) is
 begin
  for i in 0 to n-1 loop
   while r/='1' loop tick;end loop;
   d<=std_logic_vector(to_unsigned(i mod 256,8));v<='1';
   if i=n-1 then l<='1';else l<='0';end if;
   tick;v<='0';l<='0';
   if pause_input then tick;tick;end if;
  end loop;
 end;
 begin
 tick;tick;rst<='0';tick;
 packet(1);wait until done='1';tick;
 packet(33,true);wait until done='1';tick;
 packet(1472);wait until done='1';tick;
 packet(1473);tick;assert errors=1 report "oversize not rejected" severity failure;
 packet(2);wait until done='1';tick;
 -- Reset abandons partial input, never emits it.
 d<=x"AB";v<='1';tick;v<='0';rst<='1';tick;rst<='0';tick;
 packet(17);wait until done='1';tick;
 report "UDP_SIM_PASS";stop;
 end process;
 process begin wait for 200 us;assert false report "timeout" severity failure;end process;
end;
