# REG-031. flutter_inappwebview_windows 0.6.0 releases its static compositor
# under DLL_PROCESS_DETACH. Patch one local build input until upstream owns
# the shutdown. Never modify Flutter's symlinks or the global Pub cache.
function(daviewer_webview_shutdown target)
  get_target_property(root ${target} SOURCE_DIR)
  get_target_property(sources ${target} SOURCES)
  set(manager "in_app_webview/in_app_webview_manager.cpp")
  set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${root}/${manager}")
  file(READ "${root}/${manager}" code)
  set(anchor "windowWebViews.clear();")
  string(FIND "${code}" "${anchor}" found)
  if(found EQUAL -1 OR NOT manager IN_LIST sources)
    message(FATAL_ERROR "Recheck the WebView2 shutdown hook after a plugin update")
  endif()
  string(REPLACE "${anchor}" "${anchor}
    valid_ = false;
    daviewer::DeferWebViewShutdown(compositor_, graphics_context_,
                                 dispatcher_queue_controller_, rohelper_);" code "${code}")
  set(copy "${CMAKE_CURRENT_BINARY_DIR}/daviewer_webview_manager.cpp")
  file(GENERATE OUTPUT "${copy}" CONTENT "#include \"webview_shutdown.h\"\n${code}")
  list(REMOVE_ITEM sources "${manager}")
  set_property(TARGET ${target} PROPERTY SOURCES "${sources};${copy}")
  target_include_directories(${target} PRIVATE
    "${root}/in_app_webview" "${CMAKE_CURRENT_SOURCE_DIR}")
endfunction()

daviewer_webview_shutdown(flutter_inappwebview_windows_plugin)
