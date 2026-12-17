/*************************************************************************/
/*  GodotApp.java                                                        */
/*************************************************************************/
/*                       This file is part of:                           */
/*                           GODOT ENGINE                                */
/*                      https://godotengine.org                          */
/*************************************************************************/
/* Copyright (c) 2007-2022 Juan Linietsky, Ariel Manzur.                 */
/* Copyright (c) 2014-2022 Godot Engine contributors (cf. AUTHORS.md).   */
/*                                                                       */
/* Permission is hereby granted, free of charge, to any person obtaining */
/* a copy of this software and associated documentation files (the       */
/* "Software"), to deal in the Software without restriction, including   */
/* without limitation the rights to use, copy, modify, merge, publish,   */
/* distribute, sublicense, and/or sell copies of the Software, and to    */
/* permit persons to whom the Software is furnished to do so, subject to */
/* the following conditions:                                             */
/*                                                                       */
/* The above copyright notice and this permission notice shall be        */
/* included in all copies or substantial portions of the Software.       */
/*                                                                       */
/* THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,       */
/* EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF    */
/* MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.*/
/* IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY  */
/* CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT,  */
/* TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE     */
/* SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.                */
/*************************************************************************/

package com.godot.game;

import org.godotengine.godot.FullScreenGodotApp;
import org.godotengine.godot.Godot;

import android.content.Context;
import android.os.Build;
import android.os.Bundle;
import android.util.Log;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.lang.reflect.InvocationHandler;
import java.lang.reflect.Method;
import java.lang.reflect.Proxy;
import java.util.Locale;

/**
 * Template activity for Godot Android custom builds.
 * Feel free to extend and modify this class for your custom logic.
 */
public class GodotApp extends FullScreenGodotApp {
	private static final String TAG = "GodotApp";
	private static final String DATA_DIR_NAME = "YourOnlyMoveIsHUSTLE";

	private static final String FORCE_GLES2_FILE = "force_gles2";
	private static final String FORCE_GLES3_FILE = "force_gles3";

	private static final String[] GLES3_BROKEN_MODEL_PREFIXES = {
			"25028rn03",
			"25028pc03",
	};
	private static final String[] GLES3_BROKEN_CODENAMES = {
			"serenity",
	};
	private static final String GLES3_BROKEN_MARKET_NAME_PREFIX = "redmi a5";

	private Object backInvokedCallback;
	private File dataRoot;

	@Override
	public void onCreate(Bundle savedInstanceState) {
		setTheme(R.style.GodotAppMainTheme);
		migrateUserData();
		writeInstallSource();
		Log.i(TAG, "Player data folder: " + resolveDataRoot());
		super.onCreate(savedInstanceState);
		registerBackInvokedCallback();
	}

	private void writeInstallSource() {
		File dir = resolveDataRoot();
		if (dir == null) {
			return;
		}
		String source = null;
		try {
			String pkg = getPackageName();
			if (Build.VERSION.SDK_INT >= 30) {
				android.content.pm.InstallSourceInfo info = getPackageManager().getInstallSourceInfo(pkg);
				if (info != null) {
					source = info.getInstallingPackageName();
				}
			} else {
				source = getPackageManager().getInstallerPackageName(pkg);
			}
		} catch (Throwable t) {
			Log.w(TAG, "Could not read install source", t);
			return;
		}
		if (source == null) {
			source = "unknown";
		}
		File target = new File(dir, "install_source.txt");
		FileOutputStream output = null;
		try {
			output = new FileOutputStream(target);
			output.write(source.getBytes("UTF-8"));
			output.flush();
		} catch (IOException e) {
			Log.w(TAG, "Could not write install source", e);
		} finally {
			if (output != null) {
				try {
					output.close();
				} catch (IOException ignored) {
				}
			}
		}
	}

	@Override
	public File getFilesDir() {
		return resolveDataRoot();
	}

	private File resolveDataRoot() {
		if (dataRoot == null) {
			File media = resolveMediaRoot();
			if (media != null) {
				dataRoot = media;
			} else {
				File external = getExternalFilesDir(DATA_DIR_NAME);
				if (external != null && (external.isDirectory() || external.mkdirs())) {
					dataRoot = external;
				} else {
					dataRoot = super.getFilesDir();
				}
			}
		}
		return dataRoot;
	}

	private File resolveMediaRoot() {
		File[] mediaDirs = getExternalMediaDirs();
		if (mediaDirs == null) {
			return null;
		}
		for (File mediaDir : mediaDirs) {
			if (mediaDir == null) {
				continue;
			}
			File candidate = new File(mediaDir, DATA_DIR_NAME);
			if (candidate.isDirectory() || candidate.mkdirs()) {
				return candidate;
			}
		}
		return null;
	}

	private void migrateUserData() {
		final File destination = resolveDataRoot();
		if (destination == null) {
			return;
		}
		final File marker = new File(destination, ".migrated");
		if (marker.exists()) {
			return;
		}
		final File previousExternal = getExternalFilesDir(DATA_DIR_NAME);
		final File internal = super.getFilesDir();
		copySmallTopLevelFiles(previousExternal, destination);
		copySmallTopLevelFiles(internal, destination);
		Thread thread = new Thread(new Runnable() {
			@Override
			public void run() {
				copyDirectory(previousExternal, destination);
				copyDirectory(internal, destination);
				writeMigrationMarker(marker);
			}
		}, "hustle-userdata");
		thread.setDaemon(true);
		thread.start();
	}

	private void writeMigrationMarker(File marker) {
		try {
			if (!marker.exists()) {
				marker.createNewFile();
			}
		} catch (IOException e) {
			Log.w(TAG, "Could not write migration marker", e);
		}
	}

	private void copySmallTopLevelFiles(File source, File destination) {
		if (source == null || destination == null || source.equals(destination)) {
			return;
		}
		File[] files = source.listFiles();
		if (files == null || (!destination.isDirectory() && !destination.mkdirs())) {
			return;
		}
		for (File file : files) {
			if (!file.isFile() || file.length() > 4 * 1024 * 1024) {
				continue;
			}
			File target = new File(destination, file.getName());
			if (!target.exists()) {
				copyFile(file, target);
			}
		}
	}

	private void copyDirectory(File source, File destination) {
		if (source == null || destination == null || source.equals(destination)) {
			return;
		}
		File[] files = source.listFiles();
		if (files == null || (!destination.isDirectory() && !destination.mkdirs())) {
			return;
		}
		for (File file : files) {
			File target = new File(destination, file.getName());
			if (file.isDirectory()) {
				copyDirectory(file, target);
			} else if (!target.exists()) {
				copyFile(file, target);
			}
		}
	}

	private void copyFile(File source, File destination) {
		File parent = destination.getParentFile();
		if (parent != null && !parent.isDirectory() && !parent.mkdirs()) {
			return;
		}
		File temp = new File(parent, destination.getName() + ".migrating");
		FileInputStream input = null;
		FileOutputStream output = null;
		boolean copied = false;
		try {
			input = new FileInputStream(source);
			output = new FileOutputStream(temp);
			byte[] buffer = new byte[8192];
			int length;
			while ((length = input.read(buffer)) > 0) {
				output.write(buffer, 0, length);
			}
			output.flush();
			copied = true;
		} catch (IOException e) {
			Log.w(TAG, "Could not migrate " + source, e);
		} finally {
			if (input != null) {
				try {
					input.close();
				} catch (IOException ignored) {
				}
			}
			if (output != null) {
				try {
					output.close();
				} catch (IOException ignored) {
				}
			}
		}
		if (!copied || destination.exists() || !temp.renameTo(destination)) {
			temp.delete();
		}
	}

	@Override
	protected Godot initGodotInstance() {
		return new CompatGodot();
	}

	public static class CompatGodot extends Godot {
		private Boolean forceGles2;

		@Override
		public int getGLESVersionCode() {
			if (shouldForceGles2()) {
				Log.i(TAG, "Forcing GLES2 renderer on " + describeDevice());
				return 0x00020000;
			}
			return super.getGLESVersionCode();
		}

		private boolean shouldForceGles2() {
			if (forceGles2 != null) {
				return forceGles2;
			}
			boolean result = isKnownGles3BrokenDevice();
			Context context = getContext();
			if (context == null) {
				return result;
			}
			if (context instanceof GodotApp) {
				File dataDir = ((GodotApp) context).resolveDataRoot();
				if (dataDir != null) {
					if (new File(dataDir, FORCE_GLES2_FILE).isFile()) {
						Log.i(TAG, "GLES2 forced by " + FORCE_GLES2_FILE);
						result = true;
					} else if (new File(dataDir, FORCE_GLES3_FILE).isFile()) {
						Log.i(TAG, "GLES3 forced by " + FORCE_GLES3_FILE);
						result = false;
					}
				}
			}
			forceGles2 = result;
			return result;
		}
	}

	private static boolean isKnownGles3BrokenDevice() {
		String model = normalize(Build.MODEL);
		for (String prefix : GLES3_BROKEN_MODEL_PREFIXES) {
			if (model.startsWith(prefix)) {
				return true;
			}
		}
		if (model.startsWith(GLES3_BROKEN_MARKET_NAME_PREFIX)) {
			return true;
		}
		return matchesCodename(Build.DEVICE) || matchesCodename(Build.BOARD)
				|| matchesCodename(Build.HARDWARE) || matchesCodename(Build.PRODUCT);
	}

	private static boolean matchesCodename(String value) {
		String normalized = normalize(value);
		for (String codename : GLES3_BROKEN_CODENAMES) {
			if (normalized.equals(codename) || normalized.startsWith(codename + "_")) {
				return true;
			}
		}
		return false;
	}

	private static String normalize(String value) {
		return value == null ? "" : value.trim().toLowerCase(Locale.ROOT);
	}

	private static String describeDevice() {
		return Build.MANUFACTURER + " " + Build.MODEL + " (device=" + Build.DEVICE
				+ ", product=" + Build.PRODUCT + ", hardware=" + Build.HARDWARE
				+ ", sdk=" + Build.VERSION.SDK_INT + ")";
	}

	private void registerBackInvokedCallback() {
		if (Build.VERSION.SDK_INT < 33) {
			return;
		}
		try {
			Class<?> callbackClass = Class.forName("android.window.OnBackInvokedCallback");
			Class<?> dispatcherClass = Class.forName("android.window.OnBackInvokedDispatcher");
			Object dispatcher = getClass().getMethod("getOnBackInvokedDispatcher").invoke(this);
			backInvokedCallback = Proxy.newProxyInstance(getClass().getClassLoader(), new Class<?>[] { callbackClass }, new InvocationHandler() {
				@Override
				public Object invoke(Object proxy, Method method, Object[] args) {
					String name = method.getName();
					if ("onBackInvoked".equals(name)) {
						onBackPressed();
						return null;
					}
					if ("hashCode".equals(name)) {
						return System.identityHashCode(proxy);
					}
					if ("equals".equals(name)) {
						return proxy == args[0];
					}
					if ("toString".equals(name)) {
						return "GodotAppBackInvokedCallback";
					}
					return null;
				}
			});
			dispatcherClass.getMethod("registerOnBackInvokedCallback", int.class, callbackClass).invoke(dispatcher, 0, backInvokedCallback);
		} catch (Throwable ignored) {
		}
	}
}
