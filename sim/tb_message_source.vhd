library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
use std.textio.all;
entity tb_message_source is end;
architecture test of tb_message_source is
 signal clk:std_logic:='0';signal rst:std_logic:='1';
 signal ev,value,er,valid,last,ready:std_logic:='0';
 signal level,packets:std_logic_vector(31 downto 0);
 signal data:std_logic_vector(7 downto 0);
begin
 clk<=not clk after 4 ns;
 dut:entity work.message_source generic map(2,200)
 port map(clk,rst,'1',x"0000000100003039",ev,value,er,level,packets,data,valid,last,ready);
 process(clk)
 file output:text open write_mode is "source_messages.hex";
 variable ln:line;
 begin
 if rising_edge(clk) then
  if valid='1' and ready='1' then
   hwrite(ln,data);write(ln,string'(" "));
   if last='1' then writeline(output,ln);end if;
  end if;
 end if;
 end process;
 process
 procedure tick is begin wait until rising_edge(clk);wait for 1 ns;end;
 procedure event(v:std_logic) is begin assert er='1' severity failure;ev<='1';value<=v;tick;ev<='0';tick;end;
 variable saved:std_logic_vector(7 downto 0);
 begin
 tick;tick;rst<='0';tick;
 event('1');event('1');event('0');
 assert er='0' and unsigned(level)=2 report "FIFO full not exposed" severity failure;
 saved:=data;
 for i in 0 to 9 loop tick;assert data=saved and valid='1' report "unstable during backpressure" severity failure;end loop;
 -- producer attempts an overflow: must not enter FIFO or change state.
 ev<='1';value<='1';tick;ev<='0';tick;
 ready<='1';
 for i in 0 to 499 loop tick;end loop;
 assert unsigned(level)=0 severity failure;
 assert unsigned(packets)>=5 report "heartbeat missing" severity failure;
 rst<='1';tick;assert unsigned(packets)=0 and unsigned(level)=0 severity failure;
 report "SOURCE_SIM_PASS";stop;
 end process;
 process begin wait for 10 us;assert false report "timeout" severity failure;end process;
end;
