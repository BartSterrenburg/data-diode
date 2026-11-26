library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
-- Write-only Clause 22 master. MDIO has no input port or input sampling.
entity phy_tx_init is
 generic(RESET_CYCLES:positive:=2500000;WAIT_CYCLES:positive:=12500000;HALF_MDC:positive:=63);
 port(clk,rst:in std_logic;phy_reset_n:out std_logic;mdc:out std_logic;
      mdio_data,mdio_oe,ready:out std_logic);
end;
architecture rtl of phy_tx_init is
 type state_t is(hold_reset,settle,load,transfer,finished);
 signal state:state_t:=hold_reset;
 signal timer:natural range 0 to RESET_CYCLES+WAIT_CYCLES:=0;
 signal divider:natural range 0 to HALF_MDC-1:=0;
 signal item:natural range 0 to 7:=0;
 signal bit_index:natural range 0 to 63:=63;
 signal frame:std_logic_vector(63 downto 0):=(others=>'1');
 signal mdc_i:std_logic:='0';
 type regs_t is array(0 to 7) of natural;
 constant regs:regs_t:=(31,4,9,13,14,13,14,0);
 type words_t is array(0 to 7) of std_logic_vector(15 downto 0);
 constant words:words_t:=(x"0000",x"0001",x"0200",x"0007",x"003C",x"4007",x"0000",x"1200");
begin
 mdc<=mdc_i;mdio_data<=frame(bit_index);
 mdio_oe<='1' when state=transfer else '0';
 ready<='1' when state=finished else '0';
 phy_reset_n<='0' when state=hold_reset else '1';
 process(clk)
 begin
 if rising_edge(clk) then
  if rst='1' then state<=hold_reset;timer<=0;divider<=0;item<=0;mdc_i<='0';bit_index<=63;
  else
   case state is
    when hold_reset => if timer=RESET_CYCLES-1 then timer<=0;state<=settle;else timer<=timer+1;end if;
    when settle => if timer=WAIT_CYCLES-1 then timer<=0;state<=load;else timer<=timer+1;end if;
    when load =>
     frame<=x"FFFFFFFF" & "01" & "01" & "00001" & std_logic_vector(to_unsigned(regs(item),5)) & "10" & words(item);
     bit_index<=63;divider<=0;mdc_i<='0';state<=transfer;
    when transfer =>
     if divider=HALF_MDC-1 then
      divider<=0;
      if mdc_i='0' then mdc_i<='1';else
       mdc_i<='0';
       if bit_index=0 then
        if item=7 then state<=finished;else item<=item+1;state<=load;end if;
       else bit_index<=bit_index-1;end if;
      end if;
     else divider<=divider+1;end if;
    when finished => null;
   end case;
  end if;
 end if;
 end process;
end;
