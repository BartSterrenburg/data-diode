library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- Store-and-forward, bounded AXI-stream-like datagram input. No RX inputs.
-- Bytes are accepted on valid AND ready. last terminates a nonempty datagram.
-- Overlong input is discarded through last, with an error pulse.
entity udp_tx is
 generic(MAX_PAYLOAD:positive:=1472);
 port(clk,rst:in std_logic;
      data_in:in std_logic_vector(7 downto 0); valid_in,last_in:in std_logic;
      ready_out:out std_logic;
      tx_data:out std_logic_vector(7 downto 0); tx_en:out std_logic;
      done,error:out std_logic);
end;
architecture rtl of udp_tx is
 type mem_t is array(0 to MAX_PAYLOAD-1) of std_logic_vector(7 downto 0);
 signal mem:mem_t;
 type state_t is (collect,discard,prepare,checksum,finish_sum,preamble,frame_body,fcs,gap);
 signal state:state_t:=collect;
 signal count:natural range 0 to MAX_PAYLOAD:=0;
 signal length:natural range 0 to MAX_PAYLOAD:=0;
 signal index:natural range 0 to MAX_PAYLOAD+64:=0;
 signal sum:unsigned(31 downto 0):=(others=>'0');
 signal udp_check,ip_check:std_logic_vector(15 downto 0);
 signal crc:unsigned(31 downto 0):=(others=>'1');
 function fold(v:unsigned(31 downto 0)) return std_logic_vector is
 variable a:unsigned(31 downto 0):=v;
 begin
  a:=resize(a(15 downto 0),32)+resize(a(31 downto 16),32);
  a:=resize(a(15 downto 0),32)+resize(a(31 downto 16),32);
  return std_logic_vector(not a(15 downto 0));
 end;
 function crc_byte(c:unsigned(31 downto 0);b:std_logic_vector(7 downto 0)) return unsigned is
 variable v:unsigned(31 downto 0):=c;
 begin
  for i in 0 to 7 loop
   if (v(0) xor b(i))='1' then v:=shift_right(v,1) xor x"EDB88320";
   else v:=shift_right(v,1);end if;
  end loop;return v;
 end;
 function hi(n:natural) return std_logic_vector is begin return std_logic_vector(to_unsigned(n/256,8));end;
 function lo(n:natural) return std_logic_vector is begin return std_logic_vector(to_unsigned(n mod 256,8));end;
 function frame_byte(i,n:natural;ic,uc:std_logic_vector(15 downto 0)) return std_logic_vector is
 begin
  case i is
   when 0 to 5 => return x"FF"; -- Ethernet broadcast, no ARP dependency
   when 6 => return x"02"; when 7 => return x"5A"; when 8 => return x"37";
   when 9 => return x"03"; when 10 => return x"00"; when 11 => return x"02";
   when 12 => return x"08"; when 13 => return x"00";
   when 14 => return x"45"; when 15 => return x"00";
   when 16 => return hi(n+28); when 17 => return lo(n+28);
   when 18|19 => return x"00";
   when 20 => return x"40"; when 21 => return x"00"; -- DF
   when 22 => return x"40"; when 23 => return x"11";
   when 24 => return ic(15 downto 8); when 25 => return ic(7 downto 0);
   when 26|30 => return x"C0"; when 27|31 => return x"A8";
   when 28|32 => return x"03"; when 29 => return x"02";
   when 33 => return x"FF"; -- 192.168.3.255 /24 broadcast
   when 34|36 => return x"13"; when 35|37 => return x"8A"; -- 5002
   when 38 => return hi(n+8); when 39 => return lo(n+8);
   when 40 => return uc(15 downto 8); when 41 => return uc(7 downto 0);
   when others => return x"00";
  end case;
 end;
begin
 assert MAX_PAYLOAD<=1472 severity failure;
 ready_out<='1' when state=collect or state=discard else '0';
 process(clk)
 variable b:std_logic_vector(7 downto 0);
 variable word:unsigned(15 downto 0);
 variable check:std_logic_vector(15 downto 0);
 variable end_body:natural;
 begin
 if rising_edge(clk) then
  tx_en<='0';tx_data<=(others=>'0');done<='0';error<='0';
  if rst='1' then state<=collect;count<=0;index<=0;crc<=(others=>'1');
  else
   case state is
    when collect =>
     if valid_in='1' then
      mem(count)<=data_in;
      if last_in='1' then length<=count+1;count<=0;state<=prepare;
      elsif count=MAX_PAYLOAD-1 then count<=0;state<=discard;
      else count<=count+1;end if;
     end if;
    when discard => if valid_in='1' and last_in='1' then error<='1';state<=collect;end if;
    when prepare =>
     -- pseudo-header + zero-checksum UDP header, all in network order
     sum<=to_unsigned(16#C0A8#+16#0302#+16#C0A8#+16#03FF#+17+2*(length+8)+2*5002,32);
     ip_check<=fold(to_unsigned(16#4500#+length+28+16#4000#+16#4011#+16#C0A8#+16#0302#+16#C0A8#+16#03FF#,32));
     index<=0;state<=checksum;
    when checksum =>
     word:=unsigned(mem(index)) & to_unsigned(0,8);
     if index+1<length then word(7 downto 0):=unsigned(mem(index+1));end if;
     sum<=sum+resize(word,32);
     if index+2>=length then state<=finish_sum;else index<=index+2;end if;
    when finish_sum =>
     check:=fold(sum);if check=x"0000" then check:=x"FFFF";end if;
     udp_check<=check;index<=0;crc<=(others=>'1');state<=preamble;
    when preamble =>
     tx_en<='1';tx_data<=x"55";
     if index=7 then tx_data<=x"D5";index<=0;state<=frame_body;else index<=index+1;end if;
    when frame_body =>
     if index<42 then b:=frame_byte(index,length,ip_check,udp_check);
     elsif index<42+length then b:=mem(index-42);else b:=x"00";end if;
     tx_en<='1';tx_data<=b;crc<=crc_byte(crc,b);
     end_body:=42+length;if end_body<60 then end_body:=60;end if;
     if index=end_body-1 then index<=0;state<=fcs;else index<=index+1;end if;
    when fcs =>
     tx_en<='1';tx_data<=std_logic_vector(not crc(8*index+7 downto 8*index));
     if index=3 then index<=0;state<=gap;else index<=index+1;end if;
    when gap =>
     if index=11 then done<='1';index<=0;state<=collect;else index<=index+1;end if;
   end case;
  end if;
 end if;
 end process;
end;
