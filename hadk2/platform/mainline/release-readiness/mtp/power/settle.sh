 case "$sample" in
 settle_device|settle_power|settle_no_power|settle_pd|settle_host|settle_no_change)
   previous=$(busctl --system --auto-start=no --timeout=2 call com.meego.usb_moded /com/meego/usb_moded com.meego.usb_moded mode_request)
   echo "earlier=$previous"
   case "$sample" in
    settle_host)
      [ "$previous" = 's "charging_only"' ]
      echo '[host] device' > "$port/data_role"
      expect=dedicated_charger;target=$expect;;
    *)
      [ "$previous" = 's "dedicated_charger"' ]
      case "$sample" in
       settle_pd|settle_device)
         echo 'host [device]' > "$port/data_role"
         if [ "$sample" = settle_pd ];then sed 's/^POWER_SUPPLY_USB_TYPE=.*/POWER_SUPPLY_USB_TYPE=C [PD] PD_PPS/' measured > "$path/uevent";fi
         expect=charging_only;target=charging_only_fallback;;
       settle_power) echo '[source] sink' > "$port/power_role";expect=undefined;target=$expect;;
       settle_no_power) sed 's/^POWER_SUPPLY_ONLINE=1/POWER_SUPPLY_ONLINE=0/' measured > "$path/uevent";expect=undefined;target=$expect;;
      esac;;
   esac
   sleep 0.94
   if [ "$sample" = settle_no_change ];then sleep 1;fi
   echo "samples=$(grep -c 'evaluate online=' /run/hw)"
   [ "$(grep -c 'evaluate online=' /run/hw)" = 2 ];;
 esac
