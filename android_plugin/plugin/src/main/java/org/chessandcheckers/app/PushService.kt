package org.chessandcheckers.app

import android.Manifest
import android.app.ActivityManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.drawable.Icon
import android.os.Build
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage
import org.chessandcheckers.plugins.R

/**
 * Mensagem de amigo com o app fechado, pelo Firebase Cloud Messaging.
 *
 * O servidor (`pocketbase/worker/push.mjs`) manda mensagem `data`, e não
 * `notification`, justamente para a decisão ficar aqui: com o app na frente não
 * se mostra nada (a bolinha da gaveta já avisa); fechado ou no fundo, a
 * notificação sai com o nome do amigo e o texto. Tocar abre o app com o id do
 * amigo na intent ([EXTRA_CHAT]), e o menu abre a conversa
 * (`GodotAppPlugin.takeChatLaunch`).
 *
 * O token novo fica guardado ([KEY_TOKEN]); o app o manda para a conta quando
 * abre (`GodotAppPlugin.pushToken`).
 */
class PushService : FirebaseMessagingService() {

    override fun onNewToken(token: String) {
        getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putString(KEY_TOKEN, token).apply()
    }

    override fun onMessageReceived(message: RemoteMessage) {
        if (inForeground()) return
        val data = message.data
        // Versão nova, mandada pela esteira de release ao tópico `updates`: o
        // mesmo aviso da consulta em segundo plano, na hora em que ela sai.
        if (data["type"] == "update") {
            data["version"]?.let { UpdateWorker.announce(this, it) }
            return
        }
        val friend = data["friend"] ?: return
        notify(this, friend, data["title"] ?: "Um amigo", data["body"] ?: "", data["type"] == "online")
    }

    private fun inForeground(): Boolean {
        val state = ActivityManager.RunningAppProcessInfo()
        ActivityManager.getMyMemoryState(state)
        return state.importance <= ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND
    }

    companion object {
        const val PREFS = "cascapp_push"
        const val KEY_TOKEN = "token"
        const val EXTRA_CHAT = "org.chessandcheckers.app.CHAT"
        /** O violeta do logo (`AppTheme.GAME_COLORS`), no círculo atrás do ícone das notificações. */
        const val COLOR = 0xFF9B7BFF.toInt()
        private const val GROUP = "cascapp"
        private const val SUMMARY_ID = 0xC46
        private const val CHANNEL = "friend-messages"
        private const val CHANNEL_ONLINE = "friends-online"

        /** Sem a permissão (Android 13+), não avisa: a mensagem espera o app abrir. */
        /**
         * [online]: o aviso "está online" (`POST /api/cascapp/online`). Canal
         * próprio, que o usuário desliga nos ajustes do Android sem perder as
         * mensagens, e id próprio, para não apagar a mensagem do mesmo amigo.
         * Tocar só abre o app.
         */
        fun notify(context: Context, friend: String, title: String, body: String, online: Boolean = false) {
            if (Build.VERSION.SDK_INT >= 33 &&
                context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
            ) return
            val launch = context.packageManager.getLaunchIntentForPackage(context.packageName) ?: return
            if (!online) launch.putExtra(EXTRA_CHAT, friend)
            val id = if (online) "online:$friend".hashCode() else friend.hashCode()
            // Um pedido por amigo: tocar na de um não abre a conversa de outro.
            val open = PendingIntent.getActivity(
                context, id, launch, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            )
            val manager = context.getSystemService(NotificationManager::class.java)
            val builder = if (Build.VERSION.SDK_INT >= 26) {
                val channel = if (online) {
                    NotificationChannel(CHANNEL_ONLINE, "Amigos online", NotificationManager.IMPORTANCE_DEFAULT)
                } else {
                    NotificationChannel(CHANNEL, "Mensagens de amigos", NotificationManager.IMPORTANCE_HIGH)
                }
                manager.createNotificationChannel(channel)
                Notification.Builder(context, channel.id)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(context)
            }
            // Sem amigo é aviso do próprio app (evento, presente do cascapp).
            val icon = when {
                online -> R.drawable.cascapp_online
                friend.isEmpty() -> R.drawable.cascapp_notice
                else -> R.drawable.cascapp_message
            }
            builder.setSmallIcon(Icon.createWithResource(context, icon))
                .setColor(COLOR)
                .setContentTitle(title)
                .setContentText(body)
                .setContentIntent(open)
                .setAutoCancel(true)
            // Uma notificação por amigo: a nova substitui a anterior dele.
            post(context, manager, id, builder)
        }

        /**
         * Mostra a notificação no grupo do app. Da segunda em diante vai junto o
         * resumo do grupo, com o ícone do cascapp: sem ele, o Android agrupa por
         * conta própria e, com ícones diferentes, põe um genérico.
         */
        fun post(context: Context, manager: NotificationManager, id: Int, builder: Notification.Builder) {
            val child = builder.setGroup(GROUP).build()
            manager.notify(id, child)
            if (!othersInGroup(manager, id)) return
            val summary = if (Build.VERSION.SDK_INT >= 26) {
                Notification.Builder(context, child.channelId)
                    .setGroupAlertBehavior(Notification.GROUP_ALERT_CHILDREN)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(context)
            }
            summary.setSmallIcon(Icon.createWithResource(context, R.drawable.cascapp_notice))
                .setColor(COLOR)
                .setGroup(GROUP)
                .setGroupSummary(true)
                .setAutoCancel(true)
            manager.notify(SUMMARY_ID, summary.build())
        }

        /** Tira a notificação `id` e, se era a última do grupo, o resumo também. */
        fun cancel(manager: NotificationManager, id: Int) {
            manager.cancel(id)
            if (!othersInGroup(manager, id)) manager.cancel(SUMMARY_ID)
        }

        // Sem contar `id`: mostrar e tirar são assíncronos, e a lista pode não
        // ter mudado ainda.
        private fun othersInGroup(manager: NotificationManager, id: Int): Boolean =
            manager.activeNotifications.any { it.notification.group == GROUP && it.id != id && it.id != SUMMARY_ID }
    }
}
