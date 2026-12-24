cmake_minimum_required(VERSION 3.24)
project(agent-board VERSION 0.12.0 LANGUAGES CXX)

# Orca Agents for Plasma: Qt 6, QML and Kirigami on top of agent-board-engine (../../engine).
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

find_package(ECM 6.0 REQUIRED NO_MODULE)
list(APPEND CMAKE_MODULE_PATH ${ECM_MODULE_PATH})
include(KDEInstallDirs)

find_package(Qt6 6.6 REQUIRED COMPONENTS Core Gui Widgets Qml Quick QuickControls2 Svg DBus Test QuickTest)
find_package(KF6 6.0 REQUIRED COMPONENTS Kirigami StatusNotifierItem GlobalAccel Notifications DBusAddons)

qt_policy(SET QTP0001 NEW)
qt_policy(SET QTP0004 NEW)

# The bridge: testable without a window.
add_library(agentboard_bridge STATIC src/keyedmodel.cpp src/engineprocess.cpp src/bridge.cpp src/boardstrings.cpp)
target_link_libraries(agentboard_bridge PUBLIC Qt6::Core)
target_include_directories(agentboard_bridge PUBLIC ${CMAKE_CURRENT_SOURCE_DIR}/src)
target_compile_definitions(agentboard_bridge PUBLIC AGENT_BOARD_SOURCE_DIR="${CMAKE_CURRENT_SOURCE_DIR}")

# The QML interface, a static QML module (the app and the QML tests link it).
set(QML_FILES
    qml/Main.qml qml/Theme.qml qml/Ui.qml qml/Phosphor.js
    qml/PIcon.qml qml/StatusIcon.qml qml/HostBadge.qml qml/Tag.qml qml/PrBadges.qml qml/Avatar.qml qml/StatusCount.qml
    qml/Pill.qml qml/PeriodMenu.qml qml/QuietButton.qml qml/HoverLabel.qml qml/Toast.qml qml/ZoomBadge.qml qml/Banner.qml qml/Tip.qml
    qml/Header.qml qml/SearchField.qml qml/SegmentedControl.qml qml/ProfilePicker.qml qml/MachinesChip.qml
    qml/ElementsPanel.qml qml/Pills.qml
    qml/BoardView.qml qml/Card.qml qml/CardMenu.qml qml/ProfilesMenu.qml qml/NoProfileMark.qml qml/WorkspaceBlock.qml qml/GroupSection.qml
    qml/BotBlock.qml qml/RunSection.qml qml/RunTaskCard.qml
    qml/Switcher.qml qml/SettingsWindow.qml qml/ReplyBox.qml qml/CloseMergedDialog.qml)
set_source_files_properties(qml/Theme.qml qml/Ui.qml PROPERTIES QT_QML_SINGLETON_TYPE TRUE)
qt_add_library(agentboard_ui STATIC)
qt_add_qml_module(agentboard_ui
    URI AgentBoard
    VERSION 1.0
    QML_FILES ${QML_FILES}
    NO_PLUGIN_OPTIONAL)
target_link_libraries(agentboard_ui PRIVATE Qt6::Quick)

qt_add_executable(agent-board src/main.cpp src/desktop.cpp)
target_compile_definitions(agent-board PRIVATE AGENT_BOARD_VERSION="${PROJECT_VERSION}")
target_link_libraries(agent-board PRIVATE agentboard_bridge agentboard_uiplugin
    Qt6::Gui Qt6::Widgets Qt6::Qml Qt6::Quick Qt6::QuickControls2 Qt6::Svg Qt6::DBus
    KF6::StatusNotifierItem KF6::GlobalAccel KF6::Notifications KF6::DBusAddons)
qt_add_resources(agent-board icons
    PREFIX /icons
    BASE ${CMAKE_CURRENT_SOURCE_DIR}/../../mac/resources
    FILES ${CMAKE_CURRENT_SOURCE_DIR}/../../mac/resources/glyph.svg ${CMAKE_CURRENT_SOURCE_DIR}/../../mac/resources/icon.svg)
# The bots' mascots (WebP: Qt's image formats plugin reads them; without it a bot shows its initial).
file(GLOB MASCOTS CONFIGURE_DEPENDS ${CMAKE_CURRENT_SOURCE_DIR}/../../mac/resources/mascots/*)
qt_add_resources(agent-board mascots PREFIX / BASE ${CMAKE_CURRENT_SOURCE_DIR}/../../mac/resources FILES ${MASCOTS})

install(TARGETS agent-board DESTINATION ${KDE_INSTALL_BINDIR})
install(FILES data/dev.hfps.agent-board.desktop DESTINATION ${KDE_INSTALL_APPDIR})
install(FILES data/agent-board.notifyrc DESTINATION ${KDE_INSTALL_KNOTIFYRCDIR})
install(FILES data/dev.hfps.agent-board.metainfo.xml DESTINATION ${KDE_INSTALL_METAINFODIR})
install(FILES ../../mac/resources/icon.svg DESTINATION ${KDE_INSTALL_FULL_ICONDIR}/hicolor/scalable/apps RENAME dev.hfps.agent-board.svg)
install(FILES ../../mac/resources/Fonts/Inter-Regular.ttf ../../mac/resources/Fonts/Inter-Medium.ttf
              ../../mac/resources/Fonts/Inter-SemiBold.ttf ../../mac/resources/Fonts/Inter-OFL-LICENSE.txt
        DESTINATION ${KDE_INSTALL_DATADIR}/agent-board/fonts)
install(DIRECTORY ../../mac/resources/en.lproj ../../mac/resources/pt-BR.lproj DESTINATION ${KDE_INSTALL_DATADIR}/agent-board/strings)

# Tests: the bridge (C++) and the QML pieces that hold logic.
include(CTest)
if(BUILD_TESTING)
    add_executable(tst_bridge tests/tst_bridge.cpp)
    target_link_libraries(tst_bridge PRIVATE agentboard_bridge Qt6::Test)
    add_test(NAME tst_bridge COMMAND tst_bridge)
    target_compile_definitions(tst_bridge PRIVATE TEST_DIR="${CMAKE_CURRENT_SOURCE_DIR}/tests")
    add_executable(tst_qml tests/tst_qml.cpp)
    target_link_libraries(tst_qml PRIVATE agentboard_bridge agentboard_uiplugin Qt6::QuickTest Qt6::Qml Qt6::Quick)
    target_compile_definitions(tst_qml PRIVATE QUICK_TEST_SOURCE_DIR="${CMAKE_CURRENT_SOURCE_DIR}/tests"
                                               AGENT_BOARD_QML_DIR="${CMAKE_CURRENT_SOURCE_DIR}/qml")
    add_test(NAME tst_qml COMMAND tst_qml -platform offscreen)
    set_tests_properties(tst_qml PROPERTIES ENVIRONMENT "QT_QUICK_CONTROLS_STYLE=Basic")
endif()
