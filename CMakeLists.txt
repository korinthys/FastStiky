cmake_minimum_required(VERSION 3.16)

project(FastStiky VERSION 0.1.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

find_package(Qt6 6.5 REQUIRED COMPONENTS Core Gui Widgets Quick QuickControls2 Qml Sql Svg)

file(GLOB_RECURSE FASTSTIKY_QML_ASSETS CONFIGURE_DEPENDS
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/*.qml"
    "${CMAKE_CURRENT_SOURCE_DIR}/qml/*.svg"
)

if(WIN32)
    set(FASTSTIKY_ICON_PATH "${CMAKE_CURRENT_SOURCE_DIR}/app.ico")
    configure_file(src/FastStiky.rc.in "${CMAKE_CURRENT_BINARY_DIR}/FastStiky.rc" @ONLY)
endif()

qt_add_executable(FastStiky WIN32
    src/main.cpp
    src/AppFonts.h
    src/AppFonts.cpp
    src/AppTray.h
    src/AppTray.cpp
    src/GlobalHotkey.h
    src/GlobalHotkey.cpp
    src/NoteStore.h
    src/NoteStore.cpp
    src/NoteListModel.h
    src/NoteListModel.cpp
    src/NoteSession.h
    src/NoteSession.cpp
    src/NoteLineHighlighter.h
    src/NoteLineHighlighter.cpp
    src/NoteImageHelper.h
    src/NoteImageHelper.cpp
    src/MarkdownPaste.h
    src/MarkdownPaste.cpp
    src/PortablePaths.h
    src/PortablePaths.cpp
)

if(MSVC)
    target_compile_options(FastStiky PRIVATE /utf-8)
endif()

target_link_libraries(FastStiky PRIVATE
    Qt6::Core
    Qt6::Gui
    Qt6::Quick
    Qt6::QuickControls2
    Qt6::Qml
    Qt6::Sql
    Qt6::Svg
)

target_link_libraries(FastStiky PRIVATE Qt6::Widgets)

if(WIN32)
    target_link_libraries(FastStiky PRIVATE shell32)
    target_sources(FastStiky PRIVATE "${CMAKE_CURRENT_BINARY_DIR}/FastStiky.rc")
endif()

qt_add_resources(FastStiky "faststiky_assets"
    PREFIX "/"
    BASE "${CMAKE_CURRENT_SOURCE_DIR}/qml"
    FILES ${FASTSTIKY_QML_ASSETS}
)

qt_add_resources(FastStiky "faststiky_app_icon"
    PREFIX "/"
    BASE "${CMAKE_CURRENT_SOURCE_DIR}"
    FILES
        "${CMAKE_CURRENT_SOURCE_DIR}/app.ico"
        "${CMAKE_CURRENT_SOURCE_DIR}/app.svg"
)
