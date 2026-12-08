
func ohosIsNetlinkDenied(err error) bool {
	return err == syscall.EACCES || err == syscall.EPERM
}

func ohosFallbackInterfaceTable(ifindex int) []Interface {
	all := []Interface{
		{
			Index: 1,
			MTU:   65536,
			Name:  "lo",
			Flags: FlagUp | FlagRunning | FlagLoopback,
		},
		{
			Index: 2,
			MTU:   1500,
			Name:  "ohos0",
			Flags: FlagUp | FlagRunning | FlagBroadcast | FlagMulticast,
		},
	}
	if ifindex == 0 {
		return all
	}
	for _, ifi := range all {
		if ifi.Index == ifindex {
			return []Interface{ifi}
		}
	}
	return nil
}

func ohosProbeOutboundV4() IP {
	fd, err := syscall.Socket(syscall.AF_INET, syscall.SOCK_DGRAM|syscall.SOCK_CLOEXEC, 0)
	if err != nil {
		return nil
	}
	defer syscall.Close(fd)
	if err := syscall.Connect(fd, &syscall.SockaddrInet4{Port: 80, Addr: [4]byte{1, 1, 1, 1}}); err != nil {
		return nil
	}
	sa, err := syscall.Getsockname(fd)
	if err != nil {
		return nil
	}
	if sa4, ok := sa.(*syscall.SockaddrInet4); ok {
		ip := IPv4(sa4.Addr[0], sa4.Addr[1], sa4.Addr[2], sa4.Addr[3])
		if !ip.IsUnspecified() {
			return ip
		}
	}
	return nil
}

func ohosProbeOutboundV6() IP {
	fd, err := syscall.Socket(syscall.AF_INET6, syscall.SOCK_DGRAM|syscall.SOCK_CLOEXEC, 0)
	if err != nil {
		return nil
	}
	defer syscall.Close(fd)
	dst := [16]byte{0x26, 0x06, 0x47, 0x00, 0x47, 0x00, 0, 0, 0, 0, 0, 0, 0, 0, 0x11, 0x11}
	if err := syscall.Connect(fd, &syscall.SockaddrInet6{Port: 80, Addr: dst}); err != nil {
		return nil
	}
	sa, err := syscall.Getsockname(fd)
	if err != nil {
		return nil
	}
	if sa6, ok := sa.(*syscall.SockaddrInet6); ok {
		ip := make(IP, IPv6len)
		copy(ip, sa6.Addr[:])
		if !ip.IsUnspecified() && !ip.IsLinkLocalUnicast() {
			return ip
		}
	}
	return nil
}

func ohosFallbackInterfaceAddrTable(ifi *Interface) []Addr {
	var addrs []Addr
	if ifi == nil || ifi.Index == 1 || ifi.Name == "lo" {
		addrs = append(addrs,
			&IPNet{IP: IPv4(127, 0, 0, 1), Mask: CIDRMask(8, 32)},
			&IPNet{IP: IPv6loopback, Mask: CIDRMask(128, 128)},
		)
	}
	if ifi == nil || ifi.Index == 2 || ifi.Name == "ohos0" {
		if ip4 := ohosProbeOutboundV4(); ip4 != nil {
			addrs = append(addrs, &IPNet{IP: ip4, Mask: CIDRMask(24, 32)})
		}
		if ip6 := ohosProbeOutboundV6(); ip6 != nil {
			addrs = append(addrs, &IPNet{IP: ip6, Mask: CIDRMask(64, 128)})
		}
	}
	return addrs
}
