library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- Holds one text message in block RAM and sends it as a DIOD kind-6 datagram:
-- the 32-byte header followed by the text bytes. Words are loaded big-endian
-- while idle; commit starts the transfer and busy stays high until it is done.
entity text_source is
 generic(MAX_BYTES:positive:=1024);
 port(clk,rst,enabled:in std_logic;session:in std_logic_vector(63 downto 0);
      word:in std_logic_vector(31 downto 0);word_valid:in std_logic;
      length:in std_logic_vector(10 downto 0);commit,clear:in std_logic;
      busy:out std_logic;sent:out std_logic_vector(31 downto 0);
      data:out std_logic_vector(7 downto 0);valid,last:out std_logic;ready:in std_logic);
end;
architecture rtl of text_source is
 constant WORDS:positive:=(MAX_BYTES+3)/4;
 constant HEADER:positive:=32;
 type mem_t is array(0 to WORDS-1) of std_logic_vector(31 downto 0);
 signal mem:mem_t;
 type state_t is(idle,fetch,offer);
 signal state:state_t:=idle;
 signal wr,rd_addr:natural range 0 to WORDS-1:=0;
 signal rd_word:std_logic_vector(31 downto 0):=(others=>'0');
 signal count:natural range 0 to MAX_BYTES:=0;
 signal pos:natural range 0 to MAX_BYTES+HEADER-1:=0;
 signal seq:unsigned(31 downto 0):=(others=>'0');
 signal ticks,stamp:unsigned(63 downto 0):=(others=>'0');
 signal we:std_logic;
begin
 busy<='0' when state=idle else '1';
 sent<=std_logic_vector(seq);
 valid<='1' when state=offer else '0';
 last<='1' when pos=count+HEADER-1 else '0';
 we<=word_valid when state=idle else '0';
 rd_addr<=(pos-HEADER)/4 when pos>=HEADER else 0;
 -- No reset and a registered read, so this infers block RAM.
 process(clk)
 begin
 if rising_edge(clk) then
  if we='1' then mem(wr)<=word;end if;
  rd_word<=mem(rd_addr);
 end if;
 end process;
 process(all)
 variable lane:natural range 0 to 3;
 begin
  data<=x"00";lane:=pos mod 4;
  case pos is
   when 0 => data<=x"44";when 1 => data<=x"49";when 2 => data<=x"4F";when 3 => data<=x"44";
   when 4 => data<=x"01";when 5 => data<=x"06";
   when 6 => data<=std_logic_vector(to_unsigned(count/256,8));
   when 7 => data<=std_logic_vector(to_unsigned(count mod 256,8));
   when 8 to 15 => data<=session(63-(pos-8)*8 downto 56-(pos-8)*8);
   when 16 to 19 => data<=std_logic_vector(seq(31-(pos-16)*8 downto 24-(pos-16)*8));
   when 20 to 27 => data<=std_logic_vector(stamp(63-(pos-20)*8 downto 56-(pos-20)*8));
   when 28 to 31 => null;
   when others => data<=rd_word(31-lane*8 downto 24-lane*8);
  end case;
 end process;
 process(clk)
 begin
 if rising_edge(clk) then
  if rst='1' then
   state<=idle;wr<=0;count<=0;pos<=0;seq<=(others=>'0');ticks<=(others=>'0');
  else
   if enabled='1' then ticks<=ticks+1;end if;
   case state is
    when idle =>
     if clear='1' then wr<=0;
     elsif commit='1' then
      wr<=0;
      if enabled='1' and unsigned(length)>0 and unsigned(length)<=MAX_BYTES then
       count<=to_integer(unsigned(length));stamp<=ticks;pos<=0;state<=fetch;
      end if;
     elsif word_valid='1' and wr<WORDS-1 then wr<=wr+1;
     end if;
    -- One cycle for the RAM read of the word that holds byte pos.
    when fetch => state<=offer;
    when offer =>
     if ready='1' then
      if pos=count+HEADER-1 then seq<=seq+1;pos<=0;state<=idle;
      else pos<=pos+1;state<=fetch;end if;
     end if;
   end case;
  end if;
 end if;
 end process;
end;
