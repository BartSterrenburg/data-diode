library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
entity tb_text_source is end;
architecture test of tb_text_source is
 constant SESSION:std_logic_vector(63 downto 0):=x"0102030405060708";
 signal clk:std_logic:='0';signal rst:std_logic:='1';
 signal enabled,word_valid,commit,clear,busy:std_logic:='0';
 signal word,sent:std_logic_vector(31 downto 0):=(others=>'0');
 signal length:std_logic_vector(10 downto 0):=(others=>'0');
 signal t_data,m_data:std_logic_vector(7 downto 0);
 signal t_valid,t_last,t_ready,a_ready,m_valid,m_last:std_logic;
 signal a_valid,a_last,m_ready:std_logic:='0';
begin
 clk<=not clk after 4 ns;
 dut:entity work.text_source
  port map(clk,rst,enabled,SESSION,word,word_valid,length,commit,clear,busy,sent,t_data,t_valid,t_last,t_ready);
 mux:entity work.tx_mux
  port map(clk,rst,x"A5",a_valid,a_last,a_ready,t_data,t_valid,t_last,t_ready,m_data,m_valid,m_last,m_ready);
 process
 variable beat:natural:=0;
 procedure tick is begin wait until rising_edge(clk);wait for 1 ns;end;
 function content(i,n:natural) return std_logic_vector is
 begin return std_logic_vector(to_unsigned((i*7+n) mod 256,8));end;
 procedure load(n:natural) is
 variable w:std_logic_vector(31 downto 0);
 begin
  for i in 0 to (n+3)/4-1 loop
   for j in 0 to 3 loop w(31-j*8 downto 24-j*8):=content(i*4+j,n);end loop;
   word<=w;word_valid<='1';tick;
  end loop;
  word_valid<='0';
 end;
 procedure start(n:natural) is
 begin length<=std_logic_vector(to_unsigned(n,11));commit<='1';tick;commit<='0';end;
 -- Takes one datagram from the mux; the sink stalls one cycle in four.
 procedure take(total:out natural;first_byte:out std_logic_vector(7 downto 0);n,number:natural;check:boolean) is
 variable i:natural:=0;variable expected:std_logic_vector(7 downto 0);variable done:boolean:=false;
 begin
  while not done loop
   wait until rising_edge(clk);
   if m_valid='1' and m_ready='1' then
    if i=0 then first_byte:=m_data;end if;
    if check then
     case i is
      when 0 => expected:=x"44";when 1 => expected:=x"49";when 2 => expected:=x"4F";when 3 => expected:=x"44";
      when 4 => expected:=x"01";when 5 => expected:=x"06";
      when 6 => expected:=std_logic_vector(to_unsigned(n/256,8));
      when 7 => expected:=std_logic_vector(to_unsigned(n mod 256,8));
      when 8 to 15 => expected:=SESSION(63-(i-8)*8 downto 56-(i-8)*8);
      when 16 to 18 => expected:=x"00";
      when 19 => expected:=std_logic_vector(to_unsigned(number,8));
      when 20 to 27 => expected:=m_data;
      when 28 to 31 => expected:=x"00";
      when others => expected:=content(i-32,n);
     end case;
     assert m_data=expected report "byte "&integer'image(i)&" of message "&integer'image(number) severity failure;
     assert (m_last='1')=(i=n+31) report "last misplaced in message "&integer'image(number) severity failure;
    end if;
    i:=i+1;done:=m_last='1';
   end if;
   wait for 1 ns;
   beat:=beat+1;
   if beat mod 4=0 then m_ready<='0';else m_ready<='1';end if;
  end loop;
  total:=i;
 end;
 variable total:natural;variable first_byte:std_logic_vector(7 downto 0);
 begin
 tick;tick;rst<='0';tick;
 -- Not enabled: commit is ignored.
 load(4);start(4);tick;tick;assert busy='0' report "sent while disabled" severity failure;
 enabled<='1';tick;
 load(1);start(1);take(total,first_byte,1,0,true);assert total=33 severity failure;
 load(5);start(5);take(total,first_byte,5,1,true);assert total=37 severity failure;
 load(1024);start(1024);take(total,first_byte,1024,2,true);assert total=1056 severity failure;
 -- Clear drops words that were loaded for an abandoned message.
 word<=x"DEADBEEF";word_valid<='1';tick;word_valid<='0';clear<='1';tick;clear<='0';
 load(6);start(6);take(total,first_byte,6,3,true);assert total=38 severity failure;
 -- Out of range lengths send nothing and leave the next message intact.
 load(8);start(0);tick;tick;assert busy='0' report "zero length sent" severity failure;
 load(8);start(1025);tick;tick;assert busy='0' report "overlong sent" severity failure;
 -- Words offered while busy are ignored.
 load(3);start(3);word<=x"FFFFFFFF";word_valid<='1';tick;tick;word_valid<='0';
 take(total,first_byte,3,4,true);assert total=35 severity failure;
 -- The other stream goes first and the text datagram stays whole.
 load(9);a_valid<='1';a_last<='1';start(9);
 take(total,first_byte,0,0,false);a_valid<='0';
 assert total=1 and first_byte=x"A5" report "event stream did not go first" severity failure;
 take(total,first_byte,9,5,true);assert total=41 severity failure;
 tick;tick;assert busy='0' and unsigned(sent)=6 report "sent counter" severity failure;
 -- Reset abandons a message that is being sent.
 load(40);start(40);tick;tick;tick;rst<='1';tick;rst<='0';tick;
 assert busy='0' and m_valid='0' and unsigned(sent)=0 report "reset" severity failure;
 load(2);start(2);take(total,first_byte,2,0,true);assert total=34 severity failure;
 report "TEXT_SIM_PASS: lengths 1 to 1024, stalls, clear, bad lengths, arbitration, reset";
 stop;
 end process;
 process begin wait for 2 ms;assert false report "timeout" severity failure;end process;
end;
