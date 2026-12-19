Name:       harbour-balladeer
Summary:    YouTube Music for Sailfish OS (OpenTune port)
Version:    0.1.0
Release:    1
License:    GPLv3+
URL:        https://github.com/IsaakRichards/Balladeer
Source0:    %{name}-%{version}.tar.gz

BuildRequires:  cmake >= 3.6
BuildRequires:  pkgconfig(sailfishapp) >= 1.0.2
BuildRequires:  pkgconfig(Qt5Core)
BuildRequires:  pkgconfig(Qt5Qml)
BuildRequires:  pkgconfig(Qt5Quick)

Requires:   sailfishsilica-qt5 >= 0.10.9
Requires:   pyotherside-qml-plugin-python3-qt5 >= 1.4
Requires:   python3-base

%description
Balladeer plays YouTube Music on Sailfish OS without an account: home feed,
search, albums, artists, playlists, endless radio, synced lyrics, local
likes/playlists/history and offline downloads. A port of OpenTune, laid out
for the Commodore Callback 8020's small screen and keypad.

%prep
%setup -q -n %{name}-%{version}

%build
mkdir -p build
cd build
cmake .. -DCMAKE_INSTALL_PREFIX=%{_prefix} -DCMAKE_BUILD_TYPE=Release
make %{?_smp_mflags}

%install
rm -rf %{buildroot}
cd build
make install DESTDIR=%{buildroot}

%files
%defattr(-,root,root,-)
%{_bindir}/%{name}
%{_datadir}/%{name}
%{_datadir}/applications/%{name}.desktop
%{_datadir}/icons/hicolor/*/apps/%{name}.png
