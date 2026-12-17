library ieee;
use ieee.std_logic_1164.all;

-- Gives the UDP sender to one stream for a whole datagram. Stream a wins when
-- both wait; it carries the small event and status messages.
entity tx_mux is
 port(clk,rst:in std_logic;
      a_data:in std_logic_vector(7 downto 0);a_valid,a_last:in std_logic;a_ready:out std_logic;
      b_data:in std_logic_vector(7 downto 0);b_valid,b_last:in std_logic;b_ready:out std_logic;
      data:out std_logic_vector(7 downto 0);valid,last:out std_logic;ready:in std_logic);
end;
architecture rtl of tx_mux is
 type owner_t is(nobody,first,second);
 signal owner:owner_t:=nobody;
begin
 data<=a_data when owner=first else b_data;
 valid<=a_valid when owner=first else b_valid when owner=second else '0';
 last<=a_last when owner=first else b_last when owner=second else '0';
 a_ready<=ready when owner=first else '0';
 b_ready<=ready when owner=second else '0';
 process(clk)
 begin
 if rising_edge(clk) then
  if rst='1' then owner<=nobody;
  else
   case owner is
    when nobody =>
     if a_valid='1' then owner<=first;elsif b_valid='1' then owner<=second;end if;
    when first => if a_valid='1' and a_last='1' and ready='1' then owner<=nobody;end if;
    when second => if b_valid='1' and b_last='1' and ready='1' then owner<=nobody;end if;
   end case;
  end if;
 end if;
 end process;
end;
