library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- FIFO holds accepted events; heartbeat snapshots do not consume FIFO slots.
entity message_source is
 generic(DEPTH:positive:=256;HEARTBEAT_CYCLES:positive:=125000000);
 port(clk,rst,enabled:in std_logic;session:in std_logic_vector(63 downto 0);
      event_valid,event_value:in std_logic;event_ready:out std_logic;
      level,packets:out std_logic_vector(31 downto 0);
      data:out std_logic_vector(7 downto 0);valid,last:out std_logic;ready:in std_logic);
end;
architecture rtl of message_source is
 type entry_t is record value:std_logic;event_number:unsigned(31 downto 0);end record;
 type fifo_t is array(0 to DEPTH-1) of entry_t;
 signal fifo:fifo_t;
 signal wr,rd:natural range 0 to DEPTH-1:=0;
 signal used:natural range 0 to DEPTH:=0;
 signal event_seq,packet_seq:unsigned(31 downto 0):=(others=>'0');
 signal ticks,stamp:unsigned(63 downto 0):=(others=>'0');
 signal timer:natural range 0 to HEARTBEAT_CYCLES-1:=0;
 signal pending,active,current_led:std_logic:='0';
 signal kind:std_logic_vector(7 downto 0):=x"01";
 signal value:std_logic;
 signal selected_seq:unsigned(31 downto 0);
 signal pos:natural range 0 to 32:=0;
 function next_ptr(p:natural) return natural is begin if p=DEPTH-1 then return 0;else return p+1;end if;end;
begin
 event_ready<='1' when used<DEPTH and enabled='1' else '0';
 level<=std_logic_vector(to_unsigned(used,32));packets<=std_logic_vector(packet_seq);
 valid<=active;last<='1' when pos=32 else '0';
 process(all)
 begin
  data<=x"00";
  case pos is
   when 0 => data<=x"44";when 1 => data<=x"49";when 2 => data<=x"4F";when 3 => data<=x"44";
   when 4 => data<=x"01";when 5 => data<=kind;
   when 6 => data<=x"00";when 7 => data<=x"01"; -- payload length
   when 8 to 15 => data<=session(63-(pos-8)*8 downto 56-(pos-8)*8);
   when 16 to 19 => data<=std_logic_vector(packet_seq(31-(pos-16)*8 downto 24-(pos-16)*8));
   when 20 to 27 => data<=std_logic_vector(stamp(63-(pos-20)*8 downto 56-(pos-20)*8));
   when 28 to 31 => data<=std_logic_vector(selected_seq(31-(pos-28)*8 downto 24-(pos-28)*8));
   when 32 => data(0)<=value;
  end case;
 end process;
 process(clk)
 variable push,pop:boolean;
 begin
 if rising_edge(clk) then
  if rst='1' then
   wr<=0;rd<=0;used<=0;event_seq<=(others=>'0');packet_seq<=(others=>'0');
   ticks<=(others=>'0');timer<=0;pending<='0';active<='0';current_led<='0';pos<=0;
  elsif enabled='1' then
   ticks<=ticks+1;push:=event_valid='1' and used<DEPTH;pop:=false;
   if timer=HEARTBEAT_CYCLES-1 then timer<=0;pending<='1';else timer<=timer+1;end if;
   if push then
    fifo(wr).value<=event_value;fifo(wr).event_number<=event_seq+1;
    wr<=next_ptr(wr);event_seq<=event_seq+1;current_led<=event_value;
   end if;
   if active='0' then
    if pending='1' then
     kind<=x"02";value<=current_led;selected_seq<=event_seq;pending<='0';active<='1';stamp<=ticks;pos<=0;
    elsif used>0 then
     kind<=x"01";value<=fifo(rd).value;selected_seq<=fifo(rd).event_number;
     rd<=next_ptr(rd);pop:=true;active<='1';stamp<=ticks;pos<=0;
    end if;
   elsif ready='1' then
    if pos=32 then active<='0';pos<=0;packet_seq<=packet_seq+1;
    else pos<=pos+1;end if;
   end if;
   if push and not pop then used<=used+1;elsif pop and not push then used<=used-1;end if;
  end if;
 end if;
 end process;
end;
