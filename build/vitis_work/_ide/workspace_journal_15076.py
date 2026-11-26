# 2026-11-19T16:01:56.452289200
import vitis

client = vitis.create_client()
client.set_workspace(path="vitis_work")

platform = client.create_platform_component(name = "platform",hw_design = "U:\release\tcp_led.xsa",os = "standalone",cpu = "ps7_cortexa9_0",domain_name = "standalone")

platform = client.get_component(name="platform")
domain = platform.get_domain(name="standalone")

domain = platform.get_domain(name="standalone")

status = domain.set_config(option = "lib", param = "lwip220_dhcp", value = "true", lib_name="lwip220")

