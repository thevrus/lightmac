---
title: Qué arranca con tu Mac además de Apple
description: Un primer minuto lento suele ser apps que pediste abrir. Aquí está cómo distinguir un ítem de inicio de sesión de un resto, y qué no desactivará LightMac.
date: 2026-12-10
updated: 2026-12-11
---

Un Mac que va lento durante el primer minuto y luego fino suele seguir abriendo lo que le dijiste abrir. Apple guarda dos listas: ítems que se abren al iniciar sesión, y apps autorizadas a trabajar mientras están cerradas. Un tercer conjunto, launch agents y demonios, nunca aparece en ninguna de las dos listas. Algunos de esos son restos de apps que ya eliminaste.

## ¿Cómo veo qué se abre al iniciar sesión en un Mac?

Abre Ajustes del Sistema, General, [Ítems de inicio de sesión y extensiones](https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/mac).

Abrir al iniciar sesión son aplicaciones, documentos, carpetas y servidores que se abren cuando inicias sesión. Elimina uno seleccionándolo. La Actividad en segundo plano de las apps es el interruptor para el trabajo que una app hace mientras no está abierta, como comprobar actualizaciones o sincronizar. Son trabajos distintos. Una app puede estar ausente de Abrir al iniciar sesión y aun así ejecutarse en segundo plano.

Para ver el Mac sin ninguno de ellos, una vez, [mantén Shift](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac) mientras haces clic en Iniciar sesión, o mantén Shift durante la barra de progreso de arranque si nunca ves la ventana de inicio de sesión. Suelta Shift cuando aparezca el escritorio. Ese inicio de sesión se salta la lista. No la cambia. Si ese inicio de sesión es rápido y el siguiente vuelve a ser lento, la lista es la causa. El resto de un Mac lento, cuando el disco no es el problema, está en [¿Por qué mi Mac va lento?](/es/articles/a-full-disk-is-only-one-reason-a-mac-is-slow/).

## ¿Por qué una app eliminada aún arranca al iniciar sesión?

Eliminar una app no siempre elimina el ayudante que registró. El ayudante es un pequeño plist. Los tuyos viven en `~/Library/LaunchAgents`. Los de todos los usuarios viven en `/Library/LaunchAgents`. Los que arrancan con la máquina, como el sistema, viven en `/Library/LaunchDaemons`.

Un resto es el caso en que el programa al que apunta ese plist ya no está, y la app en la que estaba no está instalada. Aun así puede pedírsele arrancar. No puede hacer el trabajo. Esos son los primeros en desactivar, y luego en eliminar con el resto de esa app. Cómo sobreviven a la Papelera los demás archivos de la app está en [Qué queda tras eliminar una app de Mac](/es/articles/what-remains-after-you-delete-a-mac-app/).

Algunos plists vuelven a arrancar siempre que se detienen (`KeepAlive`), o con un temporizador, o cuando cambia un archivo. Esos cuestan más que un ítem que se ejecuta una vez al iniciar sesión y sale. El registro dice cuál. Léelo antes de decidir que el ítem está inactivo.

## Qué enumera LightMac, y qué deja a Ajustes del Sistema

Arranca con tu Mac, dentro de Mi Mac, lee las tres carpetas anteriores y se salta todo lo propio de Apple. `/System/Library` nunca se lee. La lista se agrupa por app, restos primero. Cada fila dice qué es, cuándo se ejecuta, y la ruta del registro.

No desactiva nada, y no elimina el plist. El único botón abre Ítems de inicio de sesión en Ajustes del Sistema, que es donde macOS te deja cambiar la lista.

La propia lista de Ítems de inicio de sesión de macOS pide una contraseña de administrador para leerse. LightMac nunca pide esa contraseña, así que esa lista se nombra como no leída, y la usas con Ajustes del Sistema. Los registros que los permisos de archivo mantienen cerrados también se nombran, y se dejan en paz.

## Qué no desactivar

Los ítems propios de Apple no están en la lista de LightMac, y no son con lo que experimentar. Un ayudante cuya app aún usas, y cuyo trabajo reconoces (una sincronización, una herramienta de barra de menús que abres cada día), se queda. Desactiva un ítem que no reconozcas, cierra sesión y vuelve a iniciarla, y mira si lo echas de menos. Luego el siguiente. Un montón de interruptores pulsados a la vez te deja sin poder decir cuál necesitaba el Mac.

Si el programa ya no está, desactivar el ítem no elimina el plist. Eliminar ese archivo pertenece al resto de la app desinstalada, y va a la Papelera, no directamente fuera del disco.

## Fuentes

- Apple, [Login Items & Extensions](https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/mac). Abrir al iniciar sesión, y Actividad en segundo plano de las apps.
- Apple, [Open items automatically when you log in](https://support.apple.com/guide/mac-help/open-items-automatically-when-you-log-in-mh15189/mac). El salto con la tecla Shift dura un inicio de sesión.
