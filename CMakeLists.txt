cmake_minimum_required(VERSION 3.6)
project(balladeer VERSION 0.1.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 11)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

find_package(Qt5 REQUIRED COMPONENTS Core Gui Qml Quick)
find_package(PkgConfig REQUIRED)
pkg_check_modules(SAILFISHAPP REQUIRED IMPORTED_TARGET sailfishapp)

add_executable(harbour-balladeer src/main.cpp src/dpad8020.cpp src/dpad8020.h)
target_link_libraries(harbour-balladeer PRIVATE Qt5::Core Qt5::Gui Qt5::Qml Qt5::Quick PkgConfig::SAILFISHAPP)

install(TARGETS harbour-balladeer RUNTIME DESTINATION bin)
install(DIRECTORY qml DESTINATION share/harbour-balladeer)
install(DIRECTORY python DESTINATION share/harbour-balladeer
        PATTERN "__pycache__" EXCLUDE PATTERN "*.pyc" EXCLUDE)
install(FILES harbour-balladeer.desktop DESTINATION share/applications)
foreach(size 86x86 108x108 128x128 172x172)
    install(FILES icons/${size}/harbour-balladeer.png DESTINATION share/icons/hicolor/${size}/apps)
endforeach()
